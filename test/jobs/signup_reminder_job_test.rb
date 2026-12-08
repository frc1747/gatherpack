require "test_helper"
require_relative "../support/signups_world"

# Sign-up reminders go out one email per person per event (spec §3.7),
# listing every sign-up of theirs at that event that is due, across sheets.
class SignupReminderJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include SignupsWorld

  setup do
    travel_to Time.zone.parse("2026-10-11 12:00")
    build_signups_world
    @sheet = create_world_sheet
    @cashier = @sheet.signup_positions.create!(name: "Cashier", capacity: 4, position: 0)
    @chips = @sheet.signup_positions.create!(name: "Chips", kind: :items, unit: "bags", capacity: 20, position: 1)
    @cookies = @sheet.signup_positions.create!(name: "Cookies", kind: :items, unit: "dozen", capacity: 20, position: 2)
    @juice = @sheet.signup_positions.create!(name: "Juice", kind: :items, unit: "jugs", capacity: 20, position: 3)
    clear_enqueued_jobs
  end

  test "a family's item sign-ups at one event get one reminder each for the parent and the student" do
    signups = [ @juice, @chips, @cookies ].map { |position| create_world_signup(position, :student, signed_up_by: person(:parent), quantity: 2) }
    clear_enqueued_jobs

    travel_to @event.start_time - 2.days
    fire(signups.first)

    assert_equal [ email_of(:parent), email_of(:student) ].sort, enqueued_email_addresses
    enqueued_emails.each do |_address, subject, body|
      assert_match "Reminder: Game Day, Sat Oct 24", subject
      assert_match "A reminder of your sign-ups for <strong>Game Day</strong>:", body
      assert_match "Sat Oct 24, 2026, 10:00 AM to 2:00 PM", body
      assert_equal 1, body.scan("Snack Stand").size, "the sheet is named once"
      assert_match(/Chips.*Bringing: 2 bags.*Cookies.*Bringing: 2 dozen.*Juice.*Bringing: 2 jugs/, body)
      assert_match "Student World: <strong>Chips</strong>", body
    end
    signups.each { |signup| assert_equal Time.current, signup.reload.reminded_at }

    clear_enqueued_jobs
    signups.drop(1).each { |signup| fire(signup) }
    assert_empty enqueued_emails, "the other sign-ups' own jobs send nothing"
  end

  test "sign-ups on two sheets at the same event go in one email, by sheet title" do
    bake_sale = create_world_sheet("Bake Sale")
    brownies = bake_sale.signup_positions.create!(name: "Brownies", kind: :items, unit: "pans", capacity: 5)
    cashier = create_world_signup(@cashier, :student)
    create_world_signup(brownies, :student, quantity: 1)
    clear_enqueued_jobs

    travel_to @event.start_time - 2.days
    fire(cashier)

    assert_equal [ email_of(:student) ], enqueued_email_addresses
    _, subject, body = enqueued_emails.first
    assert_match "Reminder: Game Day, Sat Oct 24", subject
    assert_match(/Bake Sale.*Brownies.*Bringing: 1 pan<.*Snack Stand.*Cashier/m, body)
  end

  test "sheets with different reminder days remind on their own days, each with only that day's sign-ups" do
    early = create_world_sheet("Bake Sale", reminder_days: 5)
    brownies = early.signup_positions.create!(name: "Brownies", kind: :items, unit: "pans", capacity: 5)
    cashier = create_world_signup(@cashier, :student)
    chips = create_world_signup(@chips, :student, quantity: 3)
    pans = create_world_signup(brownies, :student, quantity: 1)
    clear_enqueued_jobs

    travel_to @event.start_time - 5.days
    fire(pans)
    assert_equal [ email_of(:student) ], enqueued_email_addresses
    _, subject, body = enqueued_emails.first
    assert_match "Reminder: Brownies, Game Day", subject
    assert_no_match "Snack Stand", body
    assert_nil cashier.reload.reminded_at
    assert_nil chips.reload.reminded_at

    clear_enqueued_jobs
    travel_to @event.start_time - 2.days
    fire(cashier)
    assert_equal [ email_of(:student) ], enqueued_email_addresses
    _, subject, body = enqueued_emails.first
    assert_match "Reminder: Game Day, Sat Oct 24", subject
    assert_match(/Cashier.*Chips/, body)
    assert_no_match "Bake Sale", body
    assert_not_nil chips.reload.reminded_at
  end

  test "a single sign-up's reminder reads as before" do
    signup = create_world_signup(@cashier, :student)
    clear_enqueued_jobs

    travel_to @event.start_time - 2.days
    fire(signup)

    url = Rails.application.routes.url_helpers.signup_sheet_url(@sheet)
    assert_equal [ [ email_of(:student), "#{Settings[:title]} - Reminder: Cashier, Game Day",
      "<p>Hi Student,</p><p>A reminder: Student World is signed up for <strong>Cashier</strong> on " \
        "<a href=\"#{url}\">Snack Stand</a>.</p><p><strong>Game Day</strong><br>Sat Oct 24, 2026, 10:00 AM to 2:00 PM</p>" ] ],
      enqueued_emails
  end

  test "each person's reminder lists only the sign-ups they're a recipient of" do
    own = create_world_signup(@cashier, :student)
    for_sibling = create_world_signup(@chips, :student, on_behalf_of: person(:sibling), quantity: 2)
    by_parent = create_world_signup(@cookies, :student, signed_up_by: person(:parent), quantity: 1)
    clear_enqueued_jobs

    travel_to @event.start_time - 2.days
    fire(own)

    assert_equal [ email_of(:parent), email_of(:sibling), email_of(:student) ].sort, enqueued_email_addresses
    emails = enqueued_emails.to_h { |address, subject, body| [ address, [ subject, body ] ] }

    subject, body = emails[email_of(:student)]
    assert_match "Reminder: Game Day, Sat Oct 24", subject
    assert_match(%r{Cashier.*Chips</strong>, Bringing: 2 bags, for Sibling World.*Cookies}, body)
    cashier_line = body[%r{<li>[^<]*<strong>Cashier</strong>.*?</li>}]
    assert cashier_line, "the Cashier sign-up has its own line"
    assert_no_match(/, for /, cashier_line, "a sign-up on the taker's own behalf names no one else")

    subject, body = emails[email_of(:sibling)]
    assert_match "Reminder: Chips, Game Day", subject
    assert_match "On behalf of Sibling World", body
    assert_no_match "Cashier", body

    subject, body = emails[email_of(:parent)]
    assert_match "Reminder: Cookies, Game Day", subject
    assert_no_match "Chips", body

    [ own, for_sibling, by_parent ].each { |signup| assert_not_nil signup.reload.reminded_at }
  end

  test "cancelled, already reminded and other events' sign-ups are left out" do
    # Starts at the same moment, so its sign-up is due at the same time too.
    later = create_world_event("Other Game", @event.start_time)
    @sheet.signup_sheet_events.create!(event: later)
    firing = create_world_signup(@cashier, :student)
    cancelled = create_world_signup(@chips, :student, status: :cancelled, quantity: 1)
    reminded = create_world_signup(@cookies, :student, quantity: 1)
    reminded_at = 1.day.ago
    reminded.update_columns(reminded_at: reminded_at)
    elsewhere = create_world_signup(@juice, :student, event: later, quantity: 1)
    clear_enqueued_jobs

    travel_to @event.start_time - 2.days
    fire(firing)

    assert_equal [ email_of(:student) ], enqueued_email_addresses
    _, subject, body = enqueued_emails.first
    assert_match "Reminder: Cashier, Game Day", subject
    assert_no_match(/Chips|Cookies|Juice/, body)
    assert_nil cancelled.reload.reminded_at
    assert_equal reminded_at, reminded.reload.reminded_at
    assert_nil elsewhere.reload.reminded_at
  end

  test "a stale job for a sign-up since moved to another slot sends nothing and marks nothing" do
    firing = create_world_signup(@cashier, :student)
    other = create_world_signup(@chips, :student, quantity: 1)
    old_slot_id = firing.signup_slot_id
    firing.update_columns(signup_slot_id: slot_for(@juice).id)
    clear_enqueued_jobs

    travel_to @event.start_time - 2.days
    SignupReminderJob.perform_now(Signup.find(firing.id), old_slot_id, @event.start_time.iso8601)

    assert_empty enqueued_emails
    assert_nil firing.reload.reminded_at
    assert_nil other.reload.reminded_at
  end

  private

  # Performs a sign-up's reminder job as it was scheduled, with the sign-up
  # loaded afresh.
  def fire(signup)
    SignupReminderJob.perform_now(Signup.find(signup.id), signup.signup_slot_id, signup.event.start_time.iso8601)
  end
end
