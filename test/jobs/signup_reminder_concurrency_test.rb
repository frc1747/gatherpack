require "test_helper"
require_relative "../support/settings_test_helper"

# Two reminder jobs for one family's sign-ups at the same event firing at
# once, each on its own database connection. This needs committed data, so
# it doesn't run in a transaction and removes what it made afterwards.
class SignupReminderConcurrencyTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  self.use_transactional_tests = false

  setup do
    @restore_settings = SettingsTestHelper.apply(feature_signups: "true")
    @made = []
    @team = make(Team.create!(name: "Reminder Team", team_type: team_types(:one)))
    @parent, @student = %w[ Parent Student ].map do |name|
      user = make(User.create!(email: "reminder#{name.downcase}@example.com", password: "Password1!"))
      person = make(Person.create!(user: user, first_name: name, last_name: "Test"))
      make(Membership.create!(person: person, team: @team))
      person
    end
    @event = make(Event.create!(name: "Race Day", start_time: 1.week.from_now, end_time: 1.week.from_now + 2.hours,
      event_type: event_types(:one), team: @team))
    @sheet = make(SignupSheet.create!(title: "Race Sheet", team: @team, status: :open, reminder_days: 2))
    make(@sheet.signup_sheet_events.create!(event: @event))
  end

  teardown do
    sheet_ids = [ @sheet&.id ].compact
    slot_ids = SignupSlot.joins(:signup_position).where(signup_positions: { signup_sheet_id: sheet_ids }).ids
    made_ids = slot_ids + @made.map(&:id) + Signup.where(signup_slot_id: slot_ids).ids + SignupPosition.where(signup_sheet_id: sheet_ids).ids
    Signup.where(signup_slot_id: slot_ids).delete_all
    SignupSlot.where(id: slot_ids).delete_all
    @made.reverse_each { |record| record.class.where(id: record.id).delete_all }
    SignupPosition.where(signup_sheet_id: sheet_ids).delete_all
    AuditLog.where(item_id: made_ids).delete_all
    @restore_settings&.call
  end

  test "two jobs for one event firing at once send one email per recipient and lock in id order" do
    signups = %w[ Chips Cookies ].map do |name|
      position = @sheet.signup_positions.create!(name: name, kind: :items, unit: "bags", capacity: 5)
      Signup.create!(signup_slot: position.signup_slots.first, person: @student, signed_up_by: @parent, quantity: 1)
    end
    clear_enqueued_jobs

    travel_to @event.start_time - 2.days
    locks = []
    record_locks = lambda do |*, payload|
      next unless payload[:sql].include?("FOR UPDATE") && payload[:sql].include?(%("signups"))

      locks << [ payload[:sql], Array(payload[:type_casted_binds]).map(&:to_s) ]
    end
    ActiveSupport::Notifications.subscribed(record_locks, "sql.active_record") do
      race(signups.map(&:id)) { |signup| SignupReminderJob.perform_now(signup, signup.signup_slot_id, @event.start_time.iso8601) }
    end

    emails = enqueued_jobs.select { |job| job[:job] == SendEmailJob }.map { |job| job[:args][1] }
    assert_equal [ @parent.user.email, @student.user.email ].sort, emails.sort
    signups.each { |signup| assert_not_nil signup.reload.reminded_at }

    ids = signups.map(&:id).sort
    assert_equal 2, locks.size, "each job takes its locks in one query"
    locks.each do |sql, binds|
      assert_match(/ORDER BY "signups"."id" ASC/, sql)
      ids.each { |id| assert sql.include?(id) || binds.include?(id), "the lock covers both sign-ups: #{sql} #{binds}" }
    end
  end

  private

  def make(record)
    @made << record
    record
  end

  # Runs the block in two threads at once, each with its own connection and
  # its own copy of its sign-up.
  def race(signup_ids)
    barrier = Concurrent::CyclicBarrier.new(signup_ids.size)
    threads = signup_ids.map do |signup_id|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          signup = Signup.find(signup_id)
          barrier.wait
          yield signup
        end
      end
    end
    ActiveSupport::Dependencies.interlock.permit_concurrent_loads { threads.map(&:value) }
  end
end
