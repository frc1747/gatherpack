require "test_helper"
require "support/print_queue_world"
require "support/print_notices_helper"

# When a request is due, and ASAP.
class PrintQueue::DueDateTest < ActiveSupport::TestCase
  include PrintQueueWorld
  include PrintNoticesHelper
  include ActiveJob::TestHelper

  setup do
    @world = build_print_queue_world
    @actions = PrintQueue::Actions
    @requester = @world.requester
  end

  test "a draft saves without a date, and can't be sent without one" do
    with_print_queue(@world) do
      draft = draft_print_request(@world, needed_by: nil, asap: "1")
      assert_equal [ nil, true ], [ draft.needed_by, draft.asap ]
      assert_equal "Choose a due date.", assert_refused { @actions.submit(draft, by: @requester) }.message

      @actions.edit(draft, { needed_by: PrintQueue.today.iso8601 }, by: @requester)
      @actions.edit(draft, { needed_by: "" }, by: @requester)
      assert_nil draft.reload.needed_by
      @actions.edit(draft, { needed_by: PrintQueue.today }, by: @requester)
      @actions.submit(draft, by: @requester)
      assert draft.reload.open?
    end
  end

  test "a new or changed date can't be past, on a draft or once it's sent" do
    with_print_queue(@world) do
      yesterday = PrintQueue.today - 1
      message = "Choose today or later."
      assert_equal message, assert_refused { @actions.start_draft(by: @requester, attributes: { needed_by: yesterday }) }.message
      [ draft_print_request(@world), open_print_request(@world) ].each do |print_request|
        assert_equal message, assert_refused { @actions.edit(print_request, { needed_by: yesterday.iso8601 }, by: @requester) }.message
        assert_equal PrintQueue.today + 30, print_request.reload.needed_by
      end
    end
  end

  test "once its date has passed it can't be sent or sent again, but the rest can still be changed" do
    with_print_queue(@world) do
      draft = draft_print_request(@world, needed_by: PrintQueue.today)
      sent_back = open_print_request(@world, needed_by: PrintQueue.today)
      @actions.ask_for_changes(sent_back, by: @world.printer_a, comment: "Thicker")
      travel 1.day
      PrintQueue::Current.reset

      assert_refused(/\AChoose today or later\.\z/) { @actions.submit(draft, by: @requester) }
      assert_refused(/\AChoose today or later\.\z/) { @actions.resubmit(sent_back, by: @requester) }
      @actions.edit(sent_back, { purpose: "Another use", needed_by: sent_back.needed_by.iso8601 }, by: @requester)
      assert_equal "Another use", sent_back.reload.purpose
    end
  end

  test "one sent without a date carries on without one, and a date can't be cleared" do
    with_print_queue(@world) do
      old = open_print_request(@world)
      old.update_columns(needed_by: nil)
      @actions.edit(old, { title: "Older", needed_by: "", asap: "1" }, by: @requester)
      @actions.edit_part(old.print_parts.first, { quantity: 2 }, by: @requester)
      print = @actions.take(old, by: @world.printer_a, expected_on: Date.current).first
      @actions.start(print, by: @world.printer_a)
      assert old.reload.asap?

      @actions.edit(old, { needed_by: PrintQueue.today }, by: @requester)
      assert_refused(/\AChoose a due date\.\z/) { @actions.edit(old, { needed_by: "" }, by: @requester) }
      assert_equal PrintQueue.today, old.reload.needed_by
    end
  end

  test "the queue puts ASAP after Do first and before any date; the column sorts by date alone, none last" do
    with_print_queue(@world) do
      today = PrintQueue.today
      none = open_print_request(@world, title: "None")
      none.update_columns(needed_by: nil)
      { "Later" => {}, "Soon" => { needed_by: today + 1 }, "ASAP later" => { asap: true, needed_by: today + 9 }, "ASAP soon" => { asap: true, needed_by: today + 8 } }
        .each { |title, more| open_print_request(@world, title: title, **more) }
      first = open_print_request(@world, title: "First")
      @actions.set_do_first(first, by: @world.print_manager)

      assert_equal [ "First", "ASAP soon", "ASAP later", "Soon", "Later", "None" ], PrintRequest.to_take.map(&:title)
      assert_equal [ "Soon", "ASAP soon", "ASAP later" ], PrintRequest.ransack(s: "needed_by asc").result.first(3).map(&:title)
      assert_equal "None", PrintRequest.ransack(s: "needed_by desc").result.to_a.last.title
    end
  end

  test "to-dos put ASAP first" do
    with_print_queue(@world) do
      later = open_print_request(@world, title: "ASAP", asap: true, needed_by: PrintQueue.today + 9)
      sooner = open_print_request(@world, title: "Sooner", needed_by: PrintQueue.today + 1)
      [ sooner, later ].each { |print_request| @actions.ask_for_changes(print_request, by: @world.printer_a, comment: "Thicker") }
      PrintQueue::Current.reset
      assert_equal %w[ASAP Sooner], PrintQueue::WaitingOn.for(@requester).todos.map { |todo| todo.print_request.title }
    end
  end

  test "a blank ASAP is off" do
    with_print_queue(@world) do
      draft = @actions.start_draft(by: @requester, attributes: { asap: nil })
      assert_equal false, draft.reload.asap
      [ nil, "" ].each do |blank|
        @actions.edit(draft, { asap: true }, by: @requester)
        @actions.edit(draft, { asap: blank }, by: @requester)
        assert_equal false, draft.reload.asap
      end
    end
  end

  test "a copy starts with no date and no ASAP" do
    with_print_queue(@world) do
      copy = @actions.duplicate(open_print_request(@world, asap: true), by: @requester)
      assert_equal [ nil, false ], [ copy.needed_by, copy.asap ]
    end
  end

  test "notices and the summary say when it's due, and ASAP, which makes nothing urgent" do
    with_print_queue(@world, prints_notices: "each") do
      later = draft_print_request(@world, asap: true)
      day = later.needed_by.strftime("%a %b %-d")
      emailed_by { @actions.submit(later, by: @requester) }
      assert_match "due by #{day}, ASAP", email_to(@world.printer_a)
    end
    with_print_queue(@world) do
      assert_empty(emailed_by { open_print_request(@world, asap: true) })
      assert_match(/due by \w+ \w+ \d+, ASAP/, PrintQueue::Digest.new(@world.printer_a, since: 1.hour.ago).body)

      taken = open_print_request(@world)
      @actions.take(taken, by: @world.printer_a, expected_on: Date.current)
      emailed_by { @actions.edit(taken, { asap: true, needed_by: PrintQueue.today + 20 }, by: @requester) }
      assert_match "<li>Marked ASAP</li>", email_to(@world.printer_a)
      assert_match "<li>Due by: ", email_to(@world.printer_a)
    end
  end
end
