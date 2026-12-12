# The Sign-ups part of the Weekly Infodump's "To do" (GatherPack::Digests),
# for one reader: what they and their wards have signed up for, and the
# sheets that ask to be mentioned while they still need people.
#
# Sign-ups are the active ones at events in the next DAYS days, each under
# the person taking the place. A place taken for someone else ends "for
# <name>", so a parent's place for their child shows once, under the parent.
#
# A sheet is mentioned only when its organizer ticked mention_in_infodump
# and it's open, and only to readers in its audience whose family (their
# wards and guardians) has no active sign-up at that event. An event counts
# while it's in the next DAYS days and has an enabled slot that still needs
# someone.
class SignupsToDo
  KIND = "Sign-ups".freeze
  DAYS = 14
  # Unfilled positions named in a sheet's line before "and N more".
  NAMED_POSITIONS = 5

  attr_reader :reader

  def initialize(reader)
    @reader = reader
  end

  # GatherPack::Digests::ToDo items, soonest first: on one day, sign-ups
  # in time order, then sheets by title and event.
  def items
    return [] if reader.nil?

    (signup_items + sheet_items).sort_by(&:first).map(&:last)
  end

  private

  # [sort key, item] pairs; the key starts with the due date, then 0 to put
  # sign-ups before sheets.
  def signup_items
    Signup.active.where(signup_slot_id: upcoming_slots.select(:id), person_id: [ reader.id, *wards.map(&:id) ])
      .includes(:person, :on_behalf_of, signup_slot: [ :event, { signup_position: :signup_sheet } ])
      .reject { |signup| signup.signup_sheet.archived? }
      .map do |signup|
        item = signup_item(signup)
        position = signup.signup_position
        [ [ item.due, 0, signup.event.start_time, signup.signup_sheet.title, signup.signup_sheet.id, position.position, position.created_at, signup.created_at, signup.id ], item ]
      end
  end

  def signup_item(signup)
    position = signup.signup_position
    detail = position.items? ? "×#{signup.quantity}" : start_time_text(signup.event)
    parts = [ helpers.content_tag(:strong, position.name), (" #{detail}" if detail), ", ", signup.signup_sheet.title ]
    parts += [ ", for ", short_name(signup.on_behalf_of) ] if signup.on_behalf_of && signup.on_behalf_of_id != signup.person_id

    to_do(signup.person, helpers.safe_join(parts.compact), signup.event, signup.signup_sheet)
  end

  def sheet_items
    sheets = SignupSheet.open.where(mention_in_infodump: true)
      .where(id: SignupPosition.where(id: upcoming_slots.where(disabled: false).select(:signup_position_id)).select(:signup_sheet_id))
      .order(:title, :id).to_a
      .select { |sheet| sheet.open_to?(reader) }
    return [] if sheets.empty?

    family_ids = [ reader.id, *wards.map(&:id), *guardians.map(&:id) ].uniq
    sheets.flat_map { |sheet| needs_for(sheet, family_ids) }
  end

  # One [sort key, item] pair for each upcoming event on the sheet that
  # still needs someone and where nobody in the family has a place. A place
  # counts as the slot counts it (active or fulfilled), on a turned-off slot
  # too; only enabled slots can need someone.
  def needs_for(sheet, family_ids)
    sheet_slots = upcoming_slots.where(signup_position_id: sheet.signup_positions.select(:id))
    signups = Signup.counted.where(signup_slot_id: sheet_slots.select(:id))
    signed_up = signups.where(person_id: family_ids).or(signups.where(on_behalf_of_id: family_ids))
      .joins(:signup_slot).distinct.pluck("signup_slots.event_id")
    slots = sheet_slots.where(disabled: false).includes(:event, :signup_position).order("events.start_time", "events.id").to_a

    slots.reject { |slot| signed_up.include?(slot.event_id) }.group_by(&:event).filter_map do |event, event_slots|
      names = event_slots.select { |slot| needs_someone?(slot) }
        .sort_by { |slot| [ slot.signup_position.position, slot.signup_position.created_at ] }
        .map { |slot| slot.signup_position.name }
      next if names.empty?

      text = helpers.safe_join([ helpers.content_tag(:strong, sheet.title), " still needs: ", needs_text(names) ])
      item = to_do(reader, text, event, sheet)
      [ [ item.due, 1, sheet.title, sheet.id, event.start_time, event.id ], item ]
    end
  end

  # A capped slot needs someone while it has room; one with no cap, until
  # someone takes it.
  def needs_someone?(slot)
    slot.capacity_value ? !slot.full? : slot.used.zero?
  end

  def needs_text(names)
    listed = names.first(NAMED_POSITIONS).join(", ")
    names.size > NAMED_POSITIONS ? "#{listed} and #{names.size - NAMED_POSITIONS} more" : listed
  end

  def to_do(person, text, event, sheet)
    GatherPack::Digests::ToDo.new(person: person, kind: KIND, text: text, due: local(event.start_time).to_date,
      link: Rails.application.routes.url_helpers.signup_sheet_url(sheet))
  end

  # Slots at events that haven't ended (an event with no end time until it
  # starts) and start within DAYS days.
  def upcoming_slots
    now = Time.current
    SignupSlot.joins(:event).where("COALESCE(events.end_time, events.start_time) >= ?", now)
      .where(events: { start_time: ..(now + DAYS.days) })
  end

  # "9:00 AM", or nil while the event's time isn't set.
  def start_time_text(event)
    local(event.start_time).strftime("%-l:%M %p") unless SignupNotices.time_unset?(event.start_time, event.end_time)
  end

  def short_name(person)
    person.first_name.to_s.strip.presence || person.display_name.to_s
  end

  def local(time)
    SignupNotices.local(time)
  end

  # The reader's wards and guardians, where people have them.
  def wards
    @wards ||= reader.respond_to?(:wards) ? reader.wards.to_a : []
  end

  def guardians
    @guardians ||= reader.respond_to?(:guardians) ? reader.guardians.to_a : []
  end

  def helpers
    ActionController::Base.helpers
  end
end
