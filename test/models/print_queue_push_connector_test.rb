require "test_helper"
require "support/print_queue_world"
require "support/print_notices_helper"
require "support/push_connector_test_support"

class PrintQueuePushConnectorTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include PrintQueueWorld
  include PrintNoticesHelper
  include PushConnectorTestSupport

  PUSH_ON = { feature_phone_notifications: "true", feature_installable_app: "true", prints_notices: "each" }.freeze

  setup do
    @world = build_print_queue_world
    @requester = @world.requester
    @follower = @world.follower
    @printer = @world.printer_a
    @manager = @world.print_manager
    @actions = PrintQueue::Actions
    @reminders = PrintQueue::Reminders
    create_push_gateway
  end

  def with_push(**overrides, &block)
    with_print_queue(@world, **PUSH_ON, **overrides, &block)
  end

  def opt_in(*people)
    people.each { |person| subscribe(person, :print_queue) }
  end

  def user_ids(*people)
    people.map { |person| person.user.id }.sort
  end

  def print_team
    [ @world.printer_a, @world.printer_b, @manager, @world.resin_printer ]
  end

  def asking
    [ @requester, @follower ]
  end

  def followed(print_request)
    @actions.follow(print_request, by: @follower)
    print_request
  end

  def followed_print(status, **options)
    print_at(@world, status, print_request: followed(open_print_request(@world)), **options)
  end

  # Runs the change with everyone opted in, under each site choice. With
  # "each", people get a push and an email alike; "daily" leaves the urgent
  # ones; "off" sends nothing. ready: makes what the change needs, before
  # anything counts. path: the page the push opens, given what ready made.
  def assert_pushed(people, title:, urgent:, ready:, path: ->(print_request) { "/print_queue/requests/#{print_request.to_param}" }, &change)
    opt_in(*@world.people)
    { "each" => true, "daily" => urgent, "off" => false }.each do |choice, told|
      with_push(prints_notices: choice) do
        thing = ready.call
        clear_enqueued_jobs
        change.call(thing)

        assert_equal told ? user_ids(*people) : [], pushed_user_ids, "pushes with the choice #{choice}"
        assert_equal told ? addresses(*people) : [], emailed, "emails with the choice #{choice}"
        next unless told

        assert_equal [ title ], push_titles.uniq
        assert_equal [ path.call(request_of(thing)) ], push_paths.uniq
      end
    end
  end

  def request_of(thing)
    case thing
    when PrintJob then thing.print_part.print_request
    when PrintPart then thing.print_request
    else thing
    end
  end

  test "submitted" do
    assert_pushed(print_team, title: "New 3D print request: Bracket", urgent: false, ready: -> { draft_print_request(@world) }) do |draft|
      @actions.submit(draft, by: @requester)
    end
  end

  test "submitted, needed soon" do
    ready = -> { draft_print_request(@world, needed_by: PrintQueue.today + 2) }
    assert_pushed(print_team, title: "New 3D print request: Bracket", urgent: true, ready: ready) { |draft| @actions.submit(draft, by: @requester) }
  end

  test "sent_again" do
    ready = lambda do
      followed_print(:taken).print_request.tap { |sent| @actions.ask_for_changes(sent, by: @world.printer_b, comment: "Too thin") }
    end
    assert_pushed([ @printer ], title: "Sent again: Bracket", urgent: true, ready: ready) { |sent| @actions.resubmit(sent, by: @requester) }
  end

  test "now_needed_soon" do
    assert_pushed(print_team, title: "Needed soon: Bracket", urgent: true, ready: -> { open_print_request(@world) }) do |sent|
      @actions.edit(sent, { needed_by: PrintQueue.today + 1 }, by: @requester)
    end
  end

  test "taken" do
    assert_pushed(asking, title: "Taken: Bracket", urgent: false, ready: -> { followed(open_print_request(@world)) }) do |sent|
      @actions.take(sent, by: @printer, expected_on: PrintQueue.today)
    end
  end

  test "expected_changed" do
    assert_pushed(asking, title: "New date: Bracket", urgent: false, ready: -> { followed_print(:taken) }) do |print|
      @actions.change_expected(print, by: @printer, on: PrintQueue.today + 5)
    end
  end

  test "given_back" do
    assert_pushed(asking, title: "Back in the queue: Bracket", urgent: false, ready: -> { followed_print(:taken) }) do |print|
      @actions.give_back(print, by: @printer)
    end
  end

  test "given_back by a manager also reaches the person who had it, whatever the others chose" do
    opt_in(*@world.people)
    with_push(prints_notices: "daily") do
      print = followed_print(:taken)
      clear_enqueued_jobs
      @actions.give_back(print, by: @manager)

      assert_equal user_ids(@printer), pushed_user_ids
      assert_equal [ "/print_queue/requests/#{print.print_request.to_param}" ], push_paths
    end
  end

  test "ready" do
    assert_pushed(asking, title: "Ready to pick up: Bracket", urgent: true, ready: -> { followed_print(:printed) }) do |print|
      @actions.drop_off(print, by: @printer, place: print_shelf)
    end
  end

  test "changes_requested" do
    assert_pushed(asking, title: "Needs changes: Bracket", urgent: true, ready: -> { followed(open_print_request(@world)) }) do |sent|
      @actions.ask_for_changes(sent, by: @printer, comment: "Too thin")
    end
  end

  test "declined, with whoever has a print of it" do
    assert_pushed(asking + [ @printer ], title: "Declined: Bracket", urgent: true, ready: -> { followed_print(:taken).print_request }) do |sent|
      @actions.decline(sent, by: @manager, comment: "Not for the club")
    end
  end

  test "cancelled" do
    assert_pushed([ @printer ], title: "Cancelled: Bracket", urgent: true, ready: -> { followed_print(:taken).print_request }) do |sent|
      @actions.cancel(sent, by: @requester)
    end
  end

  test "file_replaced" do
    assert_pushed([ @printer ], title: "New file: Bracket", urgent: true, ready: -> { followed_print(:taken).print_part }) do |part|
      @actions.replace_file(part, print_upload, by: @requester)
    end
  end

  test "edited" do
    assert_pushed([ @printer ], title: "Changed: Bracket", urgent: true, ready: -> { followed_print(:taken).print_part }) do |part|
      @actions.edit_part(part, { quantity: 4 }, by: @requester)
    end
  end

  test "problem" do
    assert_pushed([ @printer ], title: "Problem with a 3D print: Bracket", urgent: true, ready: -> { followed_print(:ready) }) do |print|
      @actions.problem(print, by: @requester, comment: "Holes too small")
    end
  end

  test "commented" do
    assert_pushed(asking + [ @printer ], title: "Comment: Bracket", urgent: false, ready: -> { followed_print(:taken).print_request }) do |sent|
      @actions.comment(sent, by: @world.teammate, comment: "Nice")
    end
  end

  test "needed_soon" do
    ready = lambda do
      PrintRequest.where.not(needed_by: nil).update_all(needed_by: nil)
      open_print_request(@world, needed_by: PrintQueue.today + 2)
    end
    assert_pushed(print_team, title: "Needed soon: Bracket", urgent: true, ready: ready) { @reminders.needed_soon }
  end

  test "overdue opens To print" do
    ready = -> { late_print }
    assert_pushed([ @printer ], title: "Past their date: your 3D prints", urgent: true, ready: ready, path: ->(_) { "/print_queue/prints" }) do
      @reminders.overdue
    end
  end

  test "overdue_managers opens To print" do
    ready = -> { late_print }
    assert_pushed([ @manager ], title: "3D prints past their date", urgent: true, ready: ready, path: ->(_) { "/print_queue/prints" }) do
      @reminders.overdue_managers
    end
  end

  test "not_picked_up" do
    ready = lambda do
      PrintJob.update_all(ready_at: nil)
      followed_print(:ready).tap { |print| print.update_columns(ready_at: 6.days.ago) }
    end
    assert_pushed(asking, title: "Still waiting for you: Bracket", urgent: true, ready: ready) { @reminders.not_picked_up }
  end

  test "digest goes to the people whose choice is a summary, and opens the requests list" do
    opt_in(*@world.people)
    { "daily" => print_team, "weekly" => print_team, "each" => [], "off" => [] }.each do |choice, people|
      with_push(prints_notices: choice) do
        PrintSummarySend.delete_all
        open_print_request(@world)
        clear_enqueued_jobs
        with_summaries(handles: false) { @reminders.digest }

        assert_equal user_ids(*people), pushed_user_ids, "pushes with the choice #{choice}"
        assert_equal addresses(*people), emailed
        assert_equal people.any? ? [ "/print_queue/requests" ] : [], push_paths.uniq
      end
    end
  end

  test "digest opens To print for someone who left the print team with a print in hand and can't open the requests list" do
    opt_in @printer
    with_push(prints_notices: "daily") do
      sent = print_at(@world, :printed).print_request
      leave_team(@printer, @world.printing)
      @actions.comment(sent, by: @requester, comment: "Is it done?")
      clear_enqueued_jobs
      with_summaries(handles: false) { @reminders.digest }

      assert_not PrintRequestPolicy.new(@printer.user, PrintRequest).index?
      assert PrintJobPolicy.new(@printer.user, PrintJob).index?
      assert_equal user_ids(@printer), pushed_user_ids
      assert_equal [ "/print_queue/prints" ], push_paths
    end
  end

  test "each person's own choice counts" do
    opt_in(*@world.people)
    with_push do
      with_choices(@requester => :each, @follower => :off) do
        print = followed_print(:printed)
        clear_enqueued_jobs
        @actions.drop_off(print, by: @printer, place: print_shelf)
        assert_equal user_ids(@requester), pushed_user_ids
      end
    end
  end

  test "people who haven't chosen the 3D prints topic get no push" do
    with_push do
      draft = draft_print_request(@world)
      subscribe @printer, :forms
      clear_enqueued_jobs
      @actions.submit(draft, by: @requester)

      assert_empty enqueued_pushes
      assert_equal addresses(*print_team), emailed
    end
  end

  test "nothing is pushed with phone notifications off, and the emails still go" do
    with_push(feature_phone_notifications: "false") do
      draft = draft_print_request(@world)
      opt_in @printer
      clear_enqueued_jobs
      @actions.submit(draft, by: @requester)

      assert_empty enqueued_pushes
      assert_equal addresses(*print_team), emailed
    end
  end

  test "nothing is pushed or emailed while the print queue is off" do
    opt_in(*@world.people)
    sent = with_push { open_print_request(@world) }
    clear_enqueued_jobs
    with_push(feature_print_queue: "false") do
      assert_equal 0, PrintNotices.new.submitted(sent)

      assert_empty enqueued_pushes
      assert_empty enqueued_emails
    end
  end

  test "a push doesn't need an email address" do
    with_push do
      draft = draft_print_request(@world)
      @printer.user.update_columns(email: "")
      opt_in @printer
      clear_enqueued_jobs
      @actions.submit(draft, by: @requester)

      assert_equal user_ids(@printer), pushed_user_ids
      assert_not_includes emailed, ""
    end
  end

  test "the emails go and nothing raises when push fails" do
    with_push do
      sent = open_print_request(@world)
      opt_in @printer
      clear_enqueued_jobs

      replacing(GatherPack::PushChannel, :deliver, ->(*, **) { raise "push is down" }) do
        assert_equal print_team.size, PrintNotices.new.submitted(sent, by: @requester)
      end
      assert_equal addresses(*print_team), emailed
    end
  end

  test "the summary's email goes even when the page to open can't be worked out" do
    opt_in @printer
    with_push(prints_notices: "daily") do
      open_print_request(@world)
      clear_enqueued_jobs
      summary = PrintQueue::Digest.new(@printer, since: 1.day.ago)
      replacing(PrintRequestPolicy, :new, ->(*) { raise "no policy today" }) do
        assert_equal 1, PrintNotices.new.digest(@printer, summary)
      end
      assert_equal addresses(@printer), emailed
      assert_empty pushed_user_ids
    end
  end

  test "a reminder only a push reached is marked, and isn't pushed again" do
    with_push do
      late_print
      @printer.user.update_columns(email: "")
      opt_in @printer
      clear_enqueued_jobs

      assert_equal 1, @reminders.overdue
      assert_equal user_ids(@printer), pushed_user_ids
      assert_empty enqueued_emails

      clear_enqueued_jobs
      assert_equal 0, @reminders.overdue
      assert_empty enqueued_pushes
    end
  end

  test "a person reached by email and push counts once" do
    with_push do
      sent = open_print_request(@world)
      opt_in @printer
      assert_equal print_team.size, PrintNotices.new.submitted(sent, by: @requester)
    end
  end

  test "an error from the emails still raises" do
    with_push do
      sent = open_print_request(@world)
      opt_in @printer
      clear_enqueued_jobs

      replacing(SendEmailJob, :perform_later, ->(*) { raise "queue is down" }) do
        assert_raises(RuntimeError) { PrintNotices.new.submitted(sent, by: @requester) }
      end
      assert_empty enqueued_pushes
    end
  end

  test "every notice PrintNotices sends is covered by the connector" do
    assert_equal PrintNotices.public_instance_methods(false).sort, PrintQueuePushConnector::ENTRY_POINTS.sort,
      "A public method on PrintNotices needs to be in PrintQueuePushConnector::ENTRY_POINTS (or made private)"
  end

  test "the 3D prints topic is offered only while the print queue is on" do
    with_settings(feature_print_queue: "true") { assert_includes GatherPack::PushTopics.keys, :print_queue }
    with_settings(feature_print_queue: "false") { assert_not_includes GatherPack::PushTopics.keys, :print_queue }
  end

  private
    # The only late print: earlier ones are no longer in hand.
    def late_print
      PrintJob.update_all(status: "collected")
      print_at(@world, :taken).tap { |print| print.update_columns(expected_on: PrintQueue.today - 5) }
    end
end
