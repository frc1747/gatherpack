require "test_helper"
require_relative "../support/signups_world"

# Sign-up notices (spec §3.7): confirmation, reminders, event time changes,
# and the signup_changed / signup_sheet_changed notifications (§3.9).
class SignupNoticesTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include SignupsWorld

  setup do
    travel_to Time.zone.parse("2026-10-11 12:00")
    build_signups_world
    @sheet = create_world_sheet
    @cashier = @sheet.signup_positions.create!(name: "Cashier", capacity: 4)
    clear_enqueued_jobs
  end

  test "a sign-up is confirmed to the person, the signer and whoever it's on behalf of" do
    Signup.place!(slot: slot_for(@cashier), person: person(:student), signed_up_by: person(:admin), on_behalf_of: person(:sibling))

    assert_equal [ email_of(:admin), email_of(:sibling), email_of(:student) ].sort, enqueued_email_addresses
    address, subject, body = enqueued_emails.first
    assert_match "Signed up: Cashier, Game Day", subject
    assert_match "Snack Stand", body
    assert_match "On behalf of Sibling World", body
    assert address.present?
  end

  test "a sign-up an organizer placed from the roster isn't confirmed to the organizer" do
    Signup.place!(slot: slot_for(@cashier), person: person(:student), signed_up_by: person(:admin), on_behalf_of: person(:sibling), placed_by_organizer: true)

    assert_equal [ email_of(:sibling), email_of(:student) ].sort, enqueued_email_addresses
  end

  test "an organizer who places themselves from the roster still gets the confirmation" do
    Signup.place!(slot: slot_for(@cashier), person: person(:admin), signed_up_by: person(:admin), placed_by_organizer: true)

    assert_equal [ email_of(:admin) ], enqueued_email_addresses
  end

  test "a guardian who signs a child up still gets the confirmation" do
    create_world_signup(@cashier, :student, signed_up_by: person(:parent))
    clear_enqueued_jobs

    SignupNotices.new.confirmation(Signup.last)
    assert_equal [ email_of(:parent), email_of(:student) ].sort, enqueued_email_addresses
  end

  test "the reminder for a roster placement goes to the taker, not the organizer" do
    placed = create_world_signup(@cashier, :student, signed_up_by: person(:admin), placed_by_organizer: true)
    own = create_world_signup(@cashier, :student2, signed_up_by: person(:parent))
    clear_enqueued_jobs

    # Both are due together, so one job reminds everyone on either.
    travel_to @event.start_time - 2.days
    SignupReminderJob.perform_now(placed, placed.signup_slot_id, @event.start_time.iso8601)
    assert_equal [ email_of(:parent), email_of(:student), email_of(:student2) ].sort, enqueued_email_addresses
    bodies = enqueued_emails.to_h { |address, _subject, body| [ address, body ] }
    assert_match "Student World is signed up", bodies[email_of(:student)]
    assert_match "StudentTwo World is signed up", bodies[email_of(:parent)]

    clear_enqueued_jobs
    SignupReminderJob.perform_now(Signup.find(own.id), own.signup_slot_id, @event.start_time.iso8601)
    assert_empty enqueued_emails
  end

  test "a time change goes to the taker of a roster placement, not the organizer" do
    create_world_signup(@cashier, :student, signed_up_by: person(:admin), placed_by_organizer: true)
    create_world_signup(@cashier, :student2, signed_up_by: person(:parent))
    clear_enqueued_jobs

    @event.update!(start_time: Time.zone.parse("2026-10-24 13:00"), end_time: Time.zone.parse("2026-10-24 17:00"))

    assert_equal [ email_of(:parent), email_of(:student), email_of(:student2) ].sort, enqueued_email_addresses
  end

  test "cancelling a roster placement tells the taker, not the organizer; other sign-ups tell the signer too" do
    placed = create_world_signup(@cashier, :student, signed_up_by: person(:admin), placed_by_organizer: true)
    own = create_world_signup(@cashier, :student2, signed_up_by: person(:parent))
    clear_enqueued_jobs

    SignupNotices.new.cancelled(placed, by: person(:admin))
    assert_equal [ email_of(:student) ], enqueued_email_addresses

    clear_enqueued_jobs
    SignupNotices.new.cancelled(own, by: person(:admin))
    assert_equal [ email_of(:parent), email_of(:student2) ].sort, enqueued_email_addresses
  end

  test "an organizer's message on a roster placement skips the organizer who placed it" do
    create_world_signup(@cashier, :student, signed_up_by: person(:admin), placed_by_organizer: true)
    clear_enqueued_jobs

    sent = SignupNotices.new.message(@sheet, @event, subject: "Parking", body: "Hi", from: person(:worker))

    assert_equal 1, sent
    assert_equal [ email_of(:student) ], enqueued_email_addresses
  end

  test "a roster placement of someone with no address still goes to the parent who placed it" do
    child = Person.create!(first_name: "Nomail", last_name: "World")
    Membership.create!(person: child, team: @students)
    signup = Signup.create!(signup_slot: slot_for(@cashier), person: child, signed_up_by: person(:parent), on_behalf_of: child, placed_by_organizer: true)
    clear_enqueued_jobs

    SignupNotices.new.confirmation(signup)
    assert_equal [ email_of(:parent) ], enqueued_email_addresses

    clear_enqueued_jobs
    SignupNotices.new.cancelled(signup, by: person(:admin))
    assert_equal [ email_of(:parent) ], enqueued_email_addresses
  end

  test "a roster placement of someone with no address goes to who it's on behalf of, not the organizer" do
    child = Person.create!(first_name: "Nomail", last_name: "World")
    Membership.create!(person: child, team: @students)
    signup = Signup.create!(signup_slot: slot_for(@cashier), person: child, signed_up_by: person(:admin), on_behalf_of: person(:sibling), placed_by_organizer: true)
    clear_enqueued_jobs

    SignupNotices.new.confirmation(signup)
    assert_equal [ email_of(:sibling) ], enqueued_email_addresses
  end

  test "a time change names whose place it is for someone who isn't the taker" do
    child = Person.create!(first_name: "Nomail", last_name: "World")
    Membership.create!(person: child, team: @students)
    Signup.create!(signup_slot: slot_for(@cashier), person: child, signed_up_by: person(:admin), on_behalf_of: child, placed_by_organizer: true)
    create_world_signup(@cashier, :student)
    clear_enqueued_jobs

    @event.update!(start_time: Time.zone.parse("2026-10-24 13:00"), end_time: Time.zone.parse("2026-10-24 17:00"))

    bodies = enqueued_emails.to_h { |address, _subject, body| [ address, body ] }
    assert_match "Nomail World is signed up for it on", bodies[email_of(:admin)]
    assert_no_match "You're signed up", bodies[email_of(:admin)]
    assert_match "You're signed up for it on", bodies[email_of(:student)]
  end

  test "someone signing themselves up gets one confirmation, and people without an address none" do
    Signup.place!(slot: slot_for(@cashier), person: person(:student), signed_up_by: person(:student))
    assert_equal [ email_of(:student) ], enqueued_email_addresses

    clear_enqueued_jobs
    no_email = Person.create!(first_name: "Nomail", last_name: "World")
    Membership.create!(person: no_email, team: @students)
    Signup.place!(slot: slot_for(@cashier), person: no_email, signed_up_by: no_email)
    assert_empty enqueued_emails
  end

  test "with no email gateway set up, sending does nothing and nothing fails" do
    assert_nil Gateway[:email_sending]

    assert_nothing_raised do
      capture_io do
        perform_enqueued_jobs do
          Signup.place!(slot: slot_for(@cashier), person: person(:student), signed_up_by: person(:student))
        end
      end
    end
  end

  test "a reminder is scheduled the sheet's reminder days before the event" do
    signup = Signup.place!(slot: slot_for(@cashier), person: person(:student), signed_up_by: person(:student))

    assert_enqueued_with(job: SignupReminderJob, args: [ signup, signup.signup_slot_id, @event.start_time.iso8601 ], at: @event.start_time - 2.days)
  end

  test "a sign-up created after its event's time changed in the same transaction may get two jobs, but only one reminder goes out" do
    # As in the production migration: one transaction fixes the event's time,
    # then places sign-ups, and every commit callback runs at the end. The
    # sign-up schedules itself and the event reschedules it; duplicates are
    # accepted because reminded_at lets only one send.
    signup = nil
    Signup.transaction do
      @event.update!(start_time: Time.zone.parse("2026-10-24 13:00"), end_time: Time.zone.parse("2026-10-24 17:00"))
      signup = Signup.place!(slot: slot_for(@cashier), person: person(:student), signed_up_by: person(:admin))
      signup.update!(signed_up_by: person(:student), status: :active)
    end

    jobs = enqueued_jobs.select { |job| job[:job] == SignupReminderJob }
    assert_equal [ 2 ], [ jobs.size ]
    assert_equal [ @event.reload.start_time.iso8601 ], jobs.map { |job| job[:args][2] }.uniq

    clear_enqueued_jobs
    travel_to @event.start_time - 2.days
    jobs.each { |job| SignupReminderJob.perform_now(Signup.find(signup.id), *job[:args][1..]) }
    assert_equal [ email_of(:student) ], enqueued_email_addresses
  end

  test "a sign-up made before its event's time changed still has its reminder moved" do
    signup = create_world_signup(@cashier, :student)
    clear_enqueued_jobs

    @event.update!(start_time: Time.zone.parse("2026-10-24 13:00"), end_time: Time.zone.parse("2026-10-24 17:00"))
    assert_enqueued_with(job: SignupReminderJob, args: [ signup, signup.signup_slot_id, @event.start_time.iso8601 ])
  end

  test "a plain status change doesn't queue a reminder" do
    signup = create_world_signup(@cashier, :student)
    clear_enqueued_jobs

    signup.update!(status: :fulfilled)
    signup.update!(status: :active)
    assert_no_enqueued_jobs only: SignupReminderJob
  end

  test "moving a sign-up to another slot reschedules its reminder" do
    other = @sheet.signup_positions.create!(name: "Cook", capacity: 2)
    signup = create_world_signup(@cashier, :student)
    clear_enqueued_jobs

    signup.change!(by: person(:admin), slot: slot_for(other))
    assert_enqueued_with(job: SignupReminderJob, args: [ signup, slot_for(other).id, @event.start_time.iso8601 ])
  end

  test "no reminder when the sheet sends none or it's already too late" do
    @sheet.update!(reminder_days: 0)
    Signup.place!(slot: slot_for(@cashier), person: person(:student), signed_up_by: person(:student))
    assert_no_enqueued_jobs only: SignupReminderJob

    @sheet.update!(reminder_days: 30)
    Signup.place!(slot: slot_for(@cashier), person: person(:student2), signed_up_by: person(:student2))
    assert_no_enqueued_jobs only: SignupReminderJob
  end

  test "the reminder goes out if the sign-up and the event's time still stand" do
    signup = create_world_signup(@cashier, :student)
    clear_enqueued_jobs

    travel_to @event.start_time - 2.days
    SignupReminderJob.perform_now(signup, signup.signup_slot_id, @event.start_time.iso8601)

    assert_equal [ email_of(:student) ], enqueued_email_addresses
    assert_match "Reminder: Cashier, Game Day", enqueued_emails.first[1]
    assert_equal Time.current, signup.reload.reminded_at

    clear_enqueued_jobs
    SignupReminderJob.perform_now(signup, signup.signup_slot_id, @event.start_time.iso8601)
    assert_empty enqueued_emails, "a reminder goes out once"
  end

  test "moving a sign-up to another position at the same date reminds once" do
    signup = Signup.place!(slot: slot_for(@cashier), person: person(:student), signed_up_by: person(:student))
    greeter = @sheet.signup_positions.create!(name: "Greeter")
    signup.change!(by: person(:admin), slot: slot_for(greeter))
    jobs = enqueued_jobs.select { |job| job[:job] == SignupReminderJob }
    assert_equal 2, jobs.size
    clear_enqueued_jobs

    travel_to @event.start_time - 2.days
    jobs.each { |job| SignupReminderJob.perform_now(Signup.find(signup.id), *job[:args][1..]) }

    assert_equal [ email_of(:student) ], enqueued_email_addresses
  end

  test "an event's time going A to B and back to A reminds once" do
    signup = create_world_signup(@cashier, :student)
    start, finish = @event.start_time, @event.end_time
    @event.update!(start_time: start + 1.hour, end_time: finish + 1.hour)
    @event.update!(start_time: start, end_time: finish)
    jobs = enqueued_jobs.select { |job| job[:job] == SignupReminderJob }
    clear_enqueued_jobs

    travel_to start - 2.days + 1.hour
    jobs.each { |job| SignupReminderJob.perform_now(Signup.find(signup.id), *job[:args][1..]) }

    assert_equal [ email_of(:student) ], enqueued_email_addresses
  end

  test "a move or time change after the reminder went out makes a new one due" do
    signup = create_world_signup(@cashier, :student)
    signup.update_columns(reminded_at: Time.current)

    @event.update!(start_time: @event.start_time + 1.day, end_time: @event.end_time + 1.day)

    assert_nil signup.reload.reminded_at
  end

  test "changing a sheet's reminder days reschedules its sign-ups' reminders" do
    @sheet.update!(reminder_days: 0)
    signup = create_world_signup(@cashier, :student)
    assert_no_enqueued_jobs only: SignupReminderJob

    @sheet.update!(reminder_days: 2)
    assert_enqueued_with(job: SignupReminderJob, args: [ signup, signup.signup_slot_id, @event.start_time.iso8601 ], at: @event.start_time - 2.days)

    @sheet.update!(reminder_days: 5)
    assert_enqueued_with(job: SignupReminderJob, at: @event.start_time - 5.days)
  end

  test "a reminder scheduled for more days than the sheet now has waits for the later one" do
    signup = create_world_signup(@cashier, :student)
    @sheet.update!(reminder_days: 5)
    clear_enqueued_jobs
    @sheet.update!(reminder_days: 2)

    travel_to @event.start_time - 5.days
    SignupReminderJob.perform_now(Signup.find(signup.id), signup.signup_slot_id, @event.start_time.iso8601)
    assert_empty enqueued_emails

    travel_to @event.start_time - 2.days
    SignupReminderJob.perform_now(Signup.find(signup.id), signup.signup_slot_id, @event.start_time.iso8601)
    assert_equal [ email_of(:student) ], enqueued_email_addresses
  end

  test "the reminder does nothing once the sign-up is cancelled or the event has moved" do
    signup = create_world_signup(@cashier, :student)
    start = @event.start_time.iso8601
    @event.update!(start_time: @event.start_time + 1.day, end_time: @event.end_time + 1.day)
    clear_enqueued_jobs

    # As the job would, with the sign-up loaded afresh.
    SignupReminderJob.perform_now(Signup.find(signup.id), signup.signup_slot_id, start)
    assert_empty enqueued_emails

    signup.cancel!
    SignupReminderJob.perform_now(Signup.find(signup.id), signup.signup_slot_id, @event.start_time.iso8601)
    assert_empty enqueued_emails
  end

  test "changing an event's time tells everyone with an active sign-up and moves their reminders" do
    active = create_world_signup(@cashier, :student, signed_up_by: person(:parent))
    create_world_signup(@cashier, :student2, status: :cancelled)
    clear_enqueued_jobs

    @event.update!(start_time: Time.zone.parse("2026-10-24 13:00"), end_time: Time.zone.parse("2026-10-24 17:00"))

    assert_equal [ email_of(:parent), email_of(:student) ].sort, enqueued_email_addresses
    _, subject, body = enqueued_emails.first
    assert_match "Time changed: Game Day", subject
    assert_match "Sat Oct 24, 2026, 10:00 AM to 2:00 PM", body
    assert_match "Sat Oct 24, 2026, 1:00 PM to 5:00 PM", body
    assert_enqueued_with(job: SignupReminderJob, args: [ active, active.signup_slot_id, @event.start_time.iso8601 ])
  end

  test "a reminder due while the feature is off waits an hour and goes out once it's on" do
    signup = create_world_signup(@cashier, :student)
    clear_enqueued_jobs
    args = [ signup, signup.signup_slot_id, @event.start_time.iso8601 ]

    travel_to @event.start_time - 2.days
    with_settings(feature_signups: "false") do
      SignupReminderJob.perform_now(*args)
      assert_empty enqueued_emails
      assert_nil signup.reload.reminded_at
      assert_enqueued_with(job: SignupReminderJob, args: args, at: 1.hour.from_now)
    end

    clear_enqueued_jobs
    travel 1.hour
    SignupReminderJob.perform_now(Signup.find(signup.id), *args[1..])
    assert_equal [ email_of(:student) ], enqueued_email_addresses
    assert_not_nil signup.reload.reminded_at
  end

  test "a reminder due while the feature is off, less than an hour before the event, is dropped" do
    signup = create_world_signup(@cashier, :student)
    clear_enqueued_jobs

    travel_to @event.start_time - 30.minutes
    with_settings(feature_signups: "false") do
      SignupReminderJob.perform_now(signup, signup.signup_slot_id, @event.start_time.iso8601)
    end

    assert_empty enqueued_emails
    assert_no_enqueued_jobs only: SignupReminderJob
    assert_nil signup.reload.reminded_at
  end

  test "an event's time change while the feature is off sends no notices but moves the reminders" do
    signup = create_world_signup(@cashier, :student)
    signup.update_columns(reminded_at: Time.current)
    clear_enqueued_jobs

    with_settings(feature_signups: "false") do
      @event.update!(start_time: Time.zone.parse("2026-10-24 13:00"), end_time: Time.zone.parse("2026-10-24 17:00"))
    end

    assert_empty enqueued_emails
    assert_enqueued_with(job: SignupReminderJob, args: [ signup, signup.signup_slot_id, @event.start_time.iso8601 ], at: @event.start_time - 2.days)
    assert_nil signup.reload.reminded_at
  end

  test "each person's time-change email names only the sheets they're on" do
    other = create_world_sheet("Secret Sheet", status: :draft)
    greeter = other.signup_positions.create!(name: "Greeter")
    create_world_signup(@cashier, :student)
    create_world_signup(greeter, :student2)
    create_world_signup(greeter, :sibling)
    create_world_signup(@cashier, :sibling)
    clear_enqueued_jobs

    @event.update!(start_time: @event.start_time + 1.hour)

    bodies = enqueued_emails.to_h { |address, _subject, body| [ address, body ] }
    assert_match "Snack Stand", bodies[email_of(:student)]
    assert_no_match "Secret Sheet", bodies[email_of(:student)]
    assert_match "Secret Sheet", bodies[email_of(:student2)]
    assert_no_match "Snack Stand", bodies[email_of(:student2)]
    assert_match(/Snack Stand.*Secret Sheet|Secret Sheet.*Snack Stand/, bodies[email_of(:sibling)])
    assert_equal 3, enqueued_emails.size
  end

  test "an event entered as 00:00 to 23:59 getting its real time is a time change" do
    placeholder = create_world_event("Picnic", Time.zone.parse("2026-11-07 00:00"))
    placeholder.update!(end_time: Time.zone.parse("2026-11-07 23:59"))
    @sheet.signup_sheet_events.create!(event: placeholder)
    create_world_signup(@cashier, :student, event: placeholder)
    clear_enqueued_jobs

    placeholder.update!(start_time: Time.zone.parse("2026-11-07 11:00"), end_time: Time.zone.parse("2026-11-07 15:00"))

    assert_equal [ email_of(:student) ], enqueued_email_addresses
    assert_match "It was: Sat Nov 7, 2026, time not set yet", enqueued_emails.first[2]
  end

  test "changing an event's name or place sends nothing" do
    create_world_signup(@cashier, :student)
    clear_enqueued_jobs

    @event.update!(name: "Homecoming", location: "Field 2")

    assert_empty enqueued_emails
  end

  test "an organizer's message goes to each person signed up for the date, one email each" do
    create_world_signup(@cashier, :student, signed_up_by: person(:parent))
    create_world_signup(@cashier, :student2, status: :fulfilled)
    create_world_signup(@cashier, :sibling, status: :cancelled)
    clear_enqueued_jobs

    sent = SignupNotices.new.message(@sheet, @event, subject: "Parking", body: "Park <b>behind</b> the gym.\n\nThanks!", from: person(:worker))

    assert_equal 3, sent
    assert_equal [ email_of(:parent), email_of(:student), email_of(:student2) ].sort, enqueued_email_addresses
    _, subject, body = enqueued_emails.first
    assert_match "Parking", subject
    assert_match "Park &lt;b&gt;behind&lt;/b&gt; the gym.", body
    assert_match "From Worker World", body
  end

  test "sign-up changes are announced as signup_changed.gatherpack" do
    changes = capture_notifications("signup_changed.gatherpack") do
      signup = Signup.place!(slot: slot_for(@cashier), person: person(:student), signed_up_by: person(:student))
      bar = @sheet.signup_positions.create!(name: "Bar")
      signup.change!(by: person(:admin), slot: slot_for(bar))
      signup.change!(by: person(:admin), note: "Only a note")
      signup.cancel!
    end

    assert_equal %i[ created moved cancelled ], changes.map { |payload| payload[:change] }
  end

  test "changes to a sheet's positions, slots and events are announced as signup_sheet_changed.gatherpack" do
    changes = capture_notifications("signup_sheet_changed.gatherpack") do
      bar = @sheet.signup_positions.create!(name: "Bar")
      slot_for(bar).update!(capacity: 3)
      @event.update!(start_time: @event.start_time + 1.hour)
    end

    assert changes.all? { |payload| payload[:signup_sheet_id] == @sheet.id }
    records = changes.map { |payload| [ payload[:record].class.name, payload[:change] ] }
    assert_includes records, [ "SignupPosition", :created ]
    assert_includes records, [ "SignupSlot", :created ]
    assert_includes records, [ "SignupSlot", :updated ]
    assert_includes records, [ "Event", :event_time ]
  end

  test "an event's time reads as not set when it runs 00:00 to 23:59" do
    assert SignupNotices.time_unset?(Time.zone.parse("2026-11-07 00:00"), Time.zone.parse("2026-11-07 23:59"))
    assert_not SignupNotices.time_unset?(Time.zone.parse("2026-11-07 00:00"), Time.zone.parse("2026-11-07 12:00"))
    assert_not SignupNotices.time_unset?(Time.zone.parse("2026-11-07 00:00"), nil)
  end

  private

  def capture_notifications(name, &block)
    payloads = []
    ActiveSupport::Notifications.subscribed(->(*, payload) { payloads << payload }, name, &block)
    payloads
  end
end
