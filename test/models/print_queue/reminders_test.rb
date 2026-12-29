require "test_helper"
require "support/print_queue_world"
require "support/print_notices_helper"

# The scheduled work: reminders, old prints, old files and old drafts.
class PrintQueue::RemindersTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include PrintQueueWorld
  include PrintNoticesHelper

  setup do
    @world = build_print_queue_world
    @requester = @world.requester
    @printer = @world.printer_a
    @actions = PrintQueue::Actions
    @reminders = PrintQueue::Reminders
  end

  def print_team
    [ @world.printer_a, @world.printer_b, @world.print_manager, @world.resin_printer ]
  end

  def finished_request(at:)
    print = print_at(@world, :collected)
    print.print_request.tap { |print_request| print_request.update_columns(finished_at: at) }
  end

  def stored_files(print_request)
    PrintFile.where(print_part_id: print_request.print_parts.select(:id)).count(&:stored?)
  end

  test "needed within 3 days and not fully taken goes to the print team once, and again when the date changes" do
    with_print_queue(@world) do
      soon = open_print_request(@world, parts: [ { name: "Clip", quantity: 3 } ], needed_by: 3.days.from_now.to_date)
      @actions.take(soon, by: @printer, expected_on: Date.current, parts: { soon.print_parts.first.id => 1 })
      open_print_request(@world, needed_by: 4.days.from_now.to_date)
      print_at(@world, :taken, print_request: open_print_request(@world, needed_by: Date.current))

      assert_equal addresses(*print_team), emailed_by { @reminders.needed_soon }
      assert_match "nobody has taken 2 × Clip", email_to(@printer)
      assert_empty emailed_by { @reminders.needed_soon }

      @actions.edit(soon, { needed_by: 2.days.from_now.to_date }, by: @requester)
      assert_equal addresses(*print_team), emailed_by { @reminders.needed_soon }
      assert_empty emailed_by { @reminders.needed_soon }
    end
  end

  test "needed soon reaches a request changed to today after it was sent, even once the day has passed, but only once" do
    with_print_queue(@world) do
      sent = open_print_request(@world)
      @actions.edit(sent, { needed_by: Date.current }, by: @requester)
      travel 1.day do
        assert_equal addresses(*print_team), emailed_by { @reminders.needed_soon }
        assert_match "was needed by", email_to(@printer)
      end
      travel(2.days) { assert_empty emailed_by { @reminders.needed_soon } }
    end
  end

  test "a reminder that fails goes out on the next run" do
    with_print_queue(@world) do
      soon = open_print_request(@world, needed_by: Date.tomorrow)
      2.times { print_at(@world, :taken, expected_on: Date.current) }
      travel 1.day do
        failing = true
        original = PrintNotices.instance_method(:deliver)
        PrintNotices.define_method(:deliver) { |*args, **options, &body| failing ? raise("no mail today") : original.bind_call(self, *args, **options, &body) }
        assert_equal [ 0, 0 ], [ @reminders.needed_soon, @reminders.overdue ]
        assert_empty soon.print_notice_marks.reload

        failing = false
        assert_equal addresses(*print_team), emailed_by { @reminders.needed_soon }
        assert_equal addresses(@printer), emailed_by { @reminders.overdue }
        assert_equal 2, email_to(@printer).scan("× Bracket").size
      ensure
        PrintNotices.define_method(:deliver, original)
        PrintNotices.send(:private, :deliver)
      end
    end
  end

  test "a mark is given back when its block fails, with what it held before" do
    with_print_queue(@world) do
      sent = open_print_request(@world)
      PrintNoticeMark.once(sent, "needed_soon", "first") { 1 }
      assert_raises(RuntimeError) { PrintNoticeMark.once(sent, "needed_soon", "second") { raise "no mail today" } }
      assert_equal [ "first" ], sent.print_notice_marks.pluck(:detail)
      assert_equal 1, PrintNoticeMark.once(sent, "needed_soon", "second") { 1 }
    end
  end

  test "a late print that's already printed asks to be dropped off" do
    with_print_queue(@world) do
      print_at(@world, :printed, expected_on: Date.current)
      travel 4.days do
        emailed_by { @reminders.overdue }
        assert_match "drop it off", email_to(@printer)
        assert_no_match "mark it printed", email_to(@printer)
        emailed_by { @reminders.overdue_managers }
        assert_match "printed but not dropped off", email_to(@world.print_manager)
      end
    end
  end

  test "a late print of a request that's over brings no reminder" do
    with_print_queue(@world) do
      cancelled = print_at(@world, :printed, expected_on: Date.current).print_request
      @actions.cancel(cancelled, by: @requester)
      declined = print_at(@world, :printed, expected_on: Date.current).print_request
      @actions.decline(declined, by: @world.print_manager)
      travel 4.days do
        assert_empty emailed_by { @reminders.overdue }
        assert_empty emailed_by { @reminders.overdue_managers }
      end
    end
  end

  test "a print a day past its date goes to the person who took it once, and again after a new date" do
    with_print_queue(@world) do
      print = print_at(@world, :taken, expected_on: Date.current)
      assert_empty emailed_by { @reminders.overdue }
      travel 1.day do
        assert_equal addresses(@printer), emailed_by { @reminders.overdue }
        assert_match "1 × Bracket", email_to(@printer)
        assert_empty emailed_by { @reminders.overdue }
        @actions.change_expected(print, by: @printer, on: Date.current)
      end
      travel 2.days do
        assert_equal addresses(@printer), emailed_by { @reminders.overdue }
        assert_empty emailed_by { @reminders.overdue }
      end
    end
  end

  test "several late prints go to their person in one email, and only the new ones later" do
    with_print_queue(@world) do
      2.times { print_at(@world, :taken, expected_on: Date.current) }
      print_at(@world, :taken, by: @world.printer_b, expected_on: Date.current)
      late = print_at(@world, :taken, print_request: open_print_request(@world, parts: [ { name: "Hinge" } ]), expected_on: Date.tomorrow)
      travel 1.day do
        assert_equal addresses(@printer, @world.printer_b), emailed_by { @reminders.overdue }
        assert_equal 2, email_to(@printer).scan("× Bracket").size
      end
      travel 2.days do
        assert_equal addresses(@printer), emailed_by { @reminders.overdue }
        assert_match late.identifier_name, email_to(@printer)
        assert_no_match "Bracket", email_to(@printer)
      end
    end
  end

  test "a print 4 days past its date goes to the print team's managers once, and again after a new date" do
    with_print_queue(@world) do
      print = print_at(@world, :printing, expected_on: Date.current)
      travel(3.days) { assert_empty emailed_by { @reminders.overdue_managers } }
      travel 4.days do
        assert_equal addresses(@world.print_manager), emailed_by { @reminders.overdue_managers }
        assert_match "Printera Example", email_to(@world.print_manager)
        assert_empty emailed_by { @reminders.overdue_managers }
        @actions.change_expected(print, by: @printer, on: Date.current)
      end
      travel(8.days) { assert_equal addresses(@world.print_manager), emailed_by { @reminders.overdue_managers } }
    end
  end

  test "a print handed over in time brings no reminder" do
    with_print_queue(@world) do
      print_at(@world, :ready, expected_on: Date.current)
      travel 4.days do
        assert_empty emailed_by { @reminders.overdue }
        assert_empty emailed_by { @reminders.overdue_managers }
      end
    end
  end

  test "ready for 5 days goes to the requester and followers once" do
    with_print_queue(@world) do
      sent = open_print_request(@world, parts: [ { name: "Clip" }, { name: "Bolt" } ])
      @actions.follow(sent, by: @world.follower)
      prints = @actions.take(sent, by: @printer, expected_on: Date.current)
      prints.each { |print| @actions.printed(print, by: @printer) }
      @actions.drop_off(prints, by: @printer, place: print_shelf)

      travel(4.days) { assert_empty emailed_by { @reminders.not_picked_up } }
      travel 5.days + 1.minute do
        assert_equal addresses(@requester, @world.follower), emailed_by { @reminders.not_picked_up }
        assert_match "(Print shelf)", email_to(@requester)
        assert_empty emailed_by { @reminders.not_picked_up }
      end
    end
  end

  test "reminders go to everyone but those who chose off, who get one if they change their mind" do
    with_print_queue(@world) do
      print_at(@world, :taken, expected_on: Date.current)
      travel 1.day do
        with_choices(@printer => :off) { assert_empty emailed_by { @reminders.overdue } }
        with_choices(@printer => :weekly) { assert_equal addresses(@printer), emailed_by { @reminders.overdue } }
      end
    end
  end

  test "the reminder job runs all four" do
    with_print_queue(@world) do
      print_at(@world, :taken, expected_on: Date.current)
      print_at(@world, :ready)
      open_print_request(@world, needed_by: 6.days.from_now.to_date)
      travel 5.days + 1.minute do
        expected = addresses(*print_team, @printer, @world.print_manager, @requester)
        assert_equal expected, emailed_by { PrintQueue::ReminderJob.perform_now }
      end
    end
  end

  test "prints ready for 14 days count as collected, by the site, and finish their request" do
    with_print_queue(@world, prints_notices: "each") do
      print = print_at(@world, :ready)
      travel(13.days) { assert_equal 0, @reminders.collect_old }
      assert_predicate print.reload, :ready?
      travel 14.days + 1.minute do
        assert_empty(emailed_by { assert_equal 1, @reminders.collect_old })
        assert_predicate print.reload, :collected?
        assert_predicate print.print_request, :done?
        assert_nil print.print_request.events.find_by!(action: "collected").actor
      end
    end
  end

  test "files of requests finished longer ago than the setting are deleted, and the record stays" do
    with_print_queue(@world) do
      old = finished_request(at: 13.months.ago)
      recent = finished_request(at: 11.months.ago)
      unfinished = print_at(@world, :ready).print_request

      assert_equal 1, @reminders.clear_files
      perform_enqueued_jobs(only: ActiveStorage::PurgeJob)

      assert_equal 0, stored_files(old)
      assert_not_nil old.reload.files_cleared_at
      assert_equal "cube-binary.stl", old.print_parts.first.current_file.filename
      assert old.events.any?
      assert_equal 1, stored_files(recent)
      assert_equal 1, stored_files(unfinished)
      assert_equal 0, @reminders.clear_files
    end
  end

  test "clearing really deletes the stored file, unless a copy of the request uses it" do
    with_print_queue(@world) do
      old = finished_request(at: 13.months.ago)
      copied = finished_request(at: 13.months.ago)
      copy = @actions.duplicate(copied, by: @requester)
      gone, shared = [ old, copied ].map { |print_request| print_request.print_parts.first.current_file.file.blob }

      assert_equal 2, @reminders.clear_files
      perform_enqueued_jobs(only: ActiveStorage::PurgeJob)

      assert_not ActiveStorage::Blob.exists?(gone.id)
      assert_not gone.service.exist?(gone.key)
      assert shared.service.exist?(shared.key)
      assert_equal 1, stored_files(copy)
    end
  end

  test "kept files, a blank setting and a different number of months are respected" do
    with_print_queue(@world) do
      kept = finished_request(at: 13.months.ago)
      @actions.keep_files(kept, by: @requester)
      assert_equal 0, @reminders.clear_files
      assert_equal 1, stored_files(kept)
    end
    with_print_queue(@world, prints_keep_files_months: "") do
      finished_request(at: 5.years.ago)
      assert_equal 0, @reminders.clear_files
    end
    with_print_queue(@world, prints_keep_files_months: "72") { assert_equal 0, @reminders.clear_files }
    with_print_queue(@world, prints_keep_files_months: "24") { assert_equal 1, @reminders.clear_files }
  end

  test "a request reopened or kept after it was picked for clearing keeps its files" do
    with_print_queue(@world) do
      cutoff = 12.months.ago
      reopened = finished_request(at: 13.months.ago)
      kept = finished_request(at: 13.months.ago)
      stale = [ reopened, kept ].map { |print_request| PrintRequest.find(print_request.id) }
      @actions.problem(reopened.print_jobs.first, by: @requester, comment: "Cracked")
      @actions.keep_files(kept, by: @requester)

      stale.each { |print_request| assert_nil @reminders.send(:clear, print_request, cutoff) }
      assert_equal 1, stored_files(reopened)
      assert_equal 1, stored_files(kept)
    end
  end

  test "drafts nobody touched for 30 days are deleted with their files" do
    with_print_queue(@world) do
      old = draft_print_request(@world)
      busy = draft_print_request(@world)
      sent = open_print_request(@world)
      blob = old.print_parts.first.current_file.file.blob

      travel(29.days) { assert_equal 0, @reminders.discard_drafts }
      travel 31.days do
        # Only the part was changed, not the draft itself.
        @actions.edit_part(busy.print_parts.first, { quantity: 2 }, by: @requester)
        assert_equal 1, @reminders.discard_drafts
        perform_enqueued_jobs(only: ActiveStorage::PurgeJob)
      end

      assert_not PrintRequest.exists?(old.id)
      assert_not ActiveStorage::Blob.exists?(blob.id)
      assert PrintRequest.exists?(busy.id)
      assert PrintRequest.exists?(sent.id)
    end
  end

  test "a draft someone took a part or a file off counts as touched" do
    with_print_queue(@world) do
      part_gone = draft_print_request(@world, parts: [ { name: "Clip" }, { name: "Bolt" } ])
      file_gone = draft_print_request(@world)
      drawing = @actions.add_file(file_gone.print_parts.first, print_upload("drawing.png"), by: @requester)
      travel 31.days do
        @actions.remove_part(part_gone.print_parts.last, by: @requester)
        @actions.remove_file(drawing, by: @requester)
        assert_equal 0, @reminders.discard_drafts
      end
    end
  end

  test "one request that fails doesn't stop the rest" do
    with_print_queue(@world) do
      2.times { print_at(@world, :ready) }
      original = @actions.method(:collect)
      calls = 0
      @actions.define_singleton_method(:collect) do |prints, by:|
        calls += 1
        raise "broken" if calls == 1

        original.call(prints, by: by)
      end
      travel(14.days + 1.minute) { assert_equal 1, @reminders.collect_old }
    ensure
      @actions.singleton_class.send(:remove_method, :collect)
    end
  end

  test "nothing runs while the feature is off" do
    with_print_queue(@world) do
      print_at(@world, :taken, expected_on: Date.current)
      print_at(@world, :ready)
      draft_print_request(@world)
    end
    old = with_print_queue(@world) { finished_request(at: 5.years.ago) }
    with_print_queue(@world, feature_print_queue: "false") do
      travel 40.days do
        sent = emailed_by do
          [ PrintQueue::DigestJob, PrintQueue::ReminderJob, PrintQueue::CleanupJob ].each(&:perform_now)
        end
        assert_empty sent
      end
    end
    assert_equal 1, stored_files(old)
    assert_equal 1, PrintRequest.draft.count
    assert_equal 1, PrintJob.ready.count
  end

  test "each job is on the schedule" do
    tasks = YAML.safe_load(GatherPack::RecurringSchedule.yaml)
    tasks = tasks.values.first if tasks.key?("production")
    %w[DigestJob ReminderJob CleanupJob].each do |job|
      assert_includes tasks.values.pluck("class"), "PrintQueue::#{job}"
    end
  end
end
