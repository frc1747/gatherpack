# Reminds the people on a sign-up its sheet's reminder_days before the
# event. Scheduled when the sign-up is made or moved, when the event's time
# changes and when the sheet's reminder_days changes. A job sends only if
# its sign-up is still active in the same slot, the event's start is the
# one it was scheduled for, the sheet's current reminder_days makes it due,
# and no reminder has gone out yet (reminded_at), so stale or duplicate
# jobs do nothing. A job that sends reminds each person once for all their
# sign-ups at the event that are due by then, on any sheet, and marks them
# all reminded. While the sign-ups feature is off, a job that is due waits
# an hour at a time (until the event starts) rather than being lost.
class SignupReminderJob < ApplicationJob
  queue_as :default

  discard_on ActiveJob::DeserializationError

  # Schedules the reminder, unless the sheet sends none (reminder_days 0)
  # or it's already too late for it. With fresh (a move or a time change),
  # a reminder already sent is forgotten, since the new date needs its own.
  def self.schedule_for(signup, fresh: false)
    days = signup.signup_sheet.reminder_days
    event = signup.event
    return if days.zero? || !signup.active?

    at = event.start_time - days.days
    return if at <= Time.current

    signup.update_columns(reminded_at: nil) if fresh && signup.reminded_at
    set(wait_until: at).perform_later(signup, signup.signup_slot_id, event.start_time.iso8601)
  end

  def perform(signup, slot_id, start_time)
    event = signup.event
    Signup.transaction do
      # The firing sign-up and every other one that may be due at its event,
      # locked together in id order so two jobs firing at once neither both
      # send nor deadlock. Each is checked again once locked.
      ids = (due_candidates(event).ids | [ signup.id ]).sort
      locked = Signup.where(id: ids).order(:id).lock
        .includes(:person, :signed_up_by, :on_behalf_of, signup_slot: [ :event, { signup_position: :signup_sheet } ]).to_a
      signup = locked.find { |record| record.id == signup.id }
      return unless signup

      event = signup.event
      days = signup.signup_sheet.reminder_days
      return unless signup.active? && signup.reminded_at.nil? && signup.signup_slot_id == slot_id
      return unless event.start_time.to_i == Time.iso8601(start_time).to_i
      return if signup.signup_sheet.archived? || days.zero? || event.start_time <= Time.current
      # Not due yet: reminder_days has shrunk since this was scheduled, and
      # a later job is waiting.
      return unless due?(signup, event)

      unless GatherPack::Features.enabled?(:signups)
        retry_at = 1.hour.from_now
        self.class.set(wait_until: retry_at).perform_later(signup, slot_id, start_time) if retry_at < event.start_time
        return
      end

      # One email per person for everything of theirs due at this event, so
      # the other sign-ups' own jobs then find them reminded and do nothing.
      due = locked.select { |other| other == signup || due?(other, event) }
      SignupNotices.new.reminder(due)
      Signup.where(id: due.map(&:id)).update_all(reminded_at: Time.current)
    end
  end

  private

  # Active, unreminded sign-ups at the event whose sheets send reminders.
  # Whether each is due yet is decided by due?, once it's locked.
  def due_candidates(event)
    Signup.active.where(reminded_at: nil).joins(signup_slot: { signup_position: :signup_sheet })
      .where(signup_slots: { event_id: event.id }).where(signup_sheets: { reminder_days: 1.. })
      .where.not(signup_sheets: { status: :archived })
  end

  # Whether a sign-up's own reminder is due now (a minute early, like its job).
  def due?(signup, event)
    sheet = signup.signup_sheet
    signup.active? && signup.reminded_at.nil? && signup.signup_slot.event_id == event.id &&
      !sheet.archived? && sheet.reminder_days.positive? && Time.current >= event.start_time - sheet.reminder_days.days - 1.minute
  end
end
