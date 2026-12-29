require "test_helper"
require "support/print_queue_world"
require "support/print_notices_helper"

# Jobs and connected apps run in UTC, so dates have to be taken in the
# site's time zone. Here it's 8pm on Monday in New York, and already Tuesday
# in UTC.
class PrintQueue::TimeZoneTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include PrintQueueWorld
  include PrintNoticesHelper

  ZONE = "America/New_York".freeze
  MONDAY = Date.new(2026, 1, 12)

  setup do
    @world = build_print_queue_world
    @printer = @world.printer_a
    @actions = PrintQueue::Actions
    @reminders = PrintQueue::Reminders
  end

  def on_monday_evening(**settings, &block)
    travel_to(evening(MONDAY)) { with_print_queue(@world, time_zone: ZONE, **settings, &block) }
  end

  def evening(date)
    ActiveSupport::TimeZone[ZONE].local(date.year, date.month, date.day, 20)
  end

  # Moves on within the block of on_monday_evening.
  def at(time)
    travel_back
    travel_to(time)
  end

  test "today is the site's day" do
    on_monday_evening do
      assert_equal MONDAY + 1, Date.current
      assert_equal MONDAY, PrintQueue.today
    end
    with_settings(time_zone: "") { assert_equal Time.now.utc.to_date, PrintQueue.today }
  end

  test "a request sent in the evening for four days on is in the summary, and one for three days on was emailed" do
    on_monday_evening do
      friday = thursday = nil
      assert_empty(emailed_by { friday = open_print_request(@world, needed_by: MONDAY + 4) })
      assert_not_empty(emailed_by { thursday = open_print_request(@world, needed_by: MONDAY + 3) })

      at Time.utc(2026, 1, 13, 10)
      requests = PrintQueue::Digest.new(@printer, since: 1.day.ago).new_requests
      assert_includes requests, friday
      assert_not_includes requests, thursday
    end
  end

  test "an edit in the evening is needed soon by the site's day" do
    on_monday_evening do
      sent = open_print_request(@world)
      assert_empty(emailed_by { @actions.edit(sent, { needed_by: MONDAY + 4 }, by: @world.requester) })
      assert_not_empty(emailed_by { @actions.edit(sent, { needed_by: MONDAY + 3 }, by: @world.requester) })
    end
  end

  test "a print can be promised for today, up to a year on, in the evening" do
    on_monday_evening do
      take = ->(on) { @actions.take(open_print_request(@world), by: @printer, expected_on: on).first.expected_on }
      assert_equal MONDAY, take.call(MONDAY.iso8601)
      assert_equal MONDAY, take.call(Time.current)
      assert_equal MONDAY + 1.year, take.call(MONDAY + 1.year)
      assert_refused(/today or a later day/) { take.call(MONDAY - 1) }
      assert_refused(/within the next year/) { take.call(MONDAY + 1.year + 1) }
    end
  end

  test "a print due today isn't late in the evening" do
    on_monday_evening do
      print = print_at(@world, :taken, expected_on: MONDAY)
      assert_not_predicate print, :overdue?
      assert_empty PrintJob.overdue
      assert_empty emailed_by { @reminders.overdue }

      at evening(MONDAY + 1)
      assert_predicate print, :overdue?
      assert_equal [ print ], PrintJob.overdue.to_a
      assert_equal addresses(@printer), emailed_by { @reminders.overdue }
      at evening(MONDAY + 3)
      assert_empty emailed_by { @reminders.overdue_managers }
      at evening(MONDAY + 4)
      assert_equal addresses(@world.print_manager), emailed_by { @reminders.overdue_managers }
    end
  end

  test "needed soon counts from the site's day, and says is on the day itself" do
    on_monday_evening do
      open_print_request(@world, needed_by: MONDAY + 4)
      assert_empty emailed_by { @reminders.needed_soon }
      open_print_request(@world, needed_by: MONDAY)
      assert_not_empty(emailed_by { @reminders.needed_soon })
      assert_match "is needed by Mon Jan 12", email_to(@printer)
    end
  end

  test "months of keeping files are counted on the site's calendar" do
    # A month before 8pm on March 31 in New York is 8pm on February 28, an
    # hour into March 1 in UTC; counted in UTC it would be March 1 at 0:00.
    on_monday_evening(prints_keep_files_months: "1") do
      print_request = print_at(@world, :collected).print_request
      at evening(Date.new(2026, 3, 31))
      print_request.update_columns(finished_at: evening(Date.new(2026, 2, 28)) + 1.minute)
      assert_equal 0, @reminders.clear_files
      print_request.update_columns(finished_at: evening(Date.new(2026, 2, 28)) - 1.minute)
      assert_equal 1, @reminders.clear_files
    end
  end

  test "the summary goes once for each of the site's days" do
    on_monday_evening do
      open_print_request(@world)
      assert_not_empty(emailed_by { @reminders.digest })
      assert_equal MONDAY, PrintSummarySend.find_by!(person: @printer).sent_on
      at evening(MONDAY) + 3.hours
      assert_empty emailed_by { @reminders.digest }
    end
  end

  test "the summary's schedule never runs twice in one local day where clocks change" do
    task = YAML.load_file(Rails.root.join("config/recurring.d/print_queue.yml")).fetch("print_queue_digest")
    hour = task["schedule"][/at (\d+)am/, 1].to_i
    runs = (0..365).map { |day| Time.utc(2026, 1, 1, hour) + day.days }
    %w[America/New_York America/Chicago America/Denver America/Los_Angeles America/Anchorage Europe/London Europe/Berlin Australia/Sydney].each do |zone|
      dates = runs.map { |run| run.in_time_zone(zone).to_date }
      assert_equal dates.uniq, dates, zone
    end
  end
end
