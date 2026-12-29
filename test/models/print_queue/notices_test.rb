require "test_helper"
require "support/print_queue_world"
require "support/print_notices_helper"

# Who hears about each change to a 3D print request, under each choice.
class PrintQueue::NoticesTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include PrintQueueWorld
  include PrintNoticesHelper

  setup do
    @world = build_print_queue_world
    @requester = @world.requester
    @follower = @world.follower
    @printer = @world.printer_a
    @actions = PrintQueue::Actions
  end

  def print_team
    [ @world.printer_a, @world.printer_b, @world.print_manager, @world.resin_printer ]
  end

  def followed(print_request)
    @actions.follow(print_request, by: @follower)
    print_request
  end

  def followed_print(status, **options)
    print_at(@world, status, print_request: followed(open_print_request(@world)), **options)
  end

  # Runs the change under each site choice, with people given as they should
  # be told. ready: makes what the change needs, before anything counts.
  def assert_told(people, urgent:, ready:, &change)
    { "each" => true, "daily" => urgent, "weekly" => urgent, "off" => false }.each do |choice, told|
      with_print_queue(@world, prints_notices: choice) do
        thing = ready.call
        assert_equal told ? addresses(*people) : [], emailed_by { change.call(thing) }, "with the choice #{choice}"
      end
    end
  end

  test "a new request goes to the print team, at once for those who chose each time" do
    assert_told(print_team, urgent: false, ready: -> { draft_print_request(@world) }) { |draft| @actions.submit(draft, by: @requester) }
  end

  test "a new request needed within 3 days goes to the whole print team but those who chose off" do
    ready = -> { draft_print_request(@world, needed_by: 3.days.from_now.to_date) }
    assert_told(print_team, urgent: true, ready: ready) { |draft| @actions.submit(draft, by: @requester) }
    later = -> { draft_print_request(@world, needed_by: 4.days.from_now.to_date) }
    assert_told(print_team, urgent: false, ready: later) { |draft| @actions.submit(draft, by: @requester) }
  end

  test "a request sent again goes to the print team" do
    ready = -> { open_print_request(@world).tap { |sent| @actions.ask_for_changes(sent, by: @printer, comment: "Too thin") } }
    assert_told(print_team, urgent: false, ready: ready) { |sent| @actions.resubmit(sent, by: @requester) }
  end

  test "a request sent again says so" do
    with_print_queue(@world, prints_notices: "each") do
      sent = open_print_request(@world)
      @actions.ask_for_changes(sent, by: @printer, comment: "Too thin")
      emailed_by { @actions.resubmit(sent, by: @requester) }
      assert enqueued_emails.all? { |_, subject, _| subject.include?("Sent again: Bracket") }
      assert_match "waiting for someone to print it", email_to(@printer)
    end
  end

  test "a request sent again with nothing left to take goes only to whoever has a print of it" do
    ready = lambda do
      followed_print(:taken).print_request.tap { |sent| @actions.ask_for_changes(sent, by: @world.printer_b, comment: "Too thin") }
    end
    assert_told([ @printer ], urgent: true, ready: ready) do |sent|
      @actions.resubmit(sent, by: @requester)
      enqueued_emails.each do |_, subject, body|
        assert_match "Sent again: Bracket", subject
        assert_no_match "waiting for someone", body
      end
    end
  end

  test "an edit that makes a request needed soon tells the print team at once, like a new urgent one" do
    [ Date.current, 3.days.from_now.to_date ].each do |date|
      assert_told(print_team, urgent: true, ready: -> { open_print_request(@world) }) { |sent| @actions.edit(sent, { needed_by: date }, by: @requester) }
    end
  end

  test "that edit tells nobody when it isn't soon, was soon already, or nothing is left to take" do
    with_print_queue(@world) do
      later = open_print_request(@world)
      assert_empty emailed_by { @actions.edit(later, { needed_by: 4.days.from_now.to_date }, by: @requester) }
      assert_empty emailed_by { @actions.edit(later, { purpose: "A stand" }, by: @requester) }
      soon = open_print_request(@world, needed_by: 3.days.from_now.to_date)
      assert_empty emailed_by { @actions.edit(soon, { needed_by: Date.current }, by: @requester) }
      taken = print_at(@world, :taken).print_request
      assert_equal addresses(@printer), emailed_by { @actions.edit(taken, { needed_by: Date.current }, by: @requester) }
      assert_match "Changed: Bracket", enqueued_emails.first[1]
    end
  end

  test "changing the date back and forth tells the print team once, and someone with a print hears once" do
    with_print_queue(@world) do
      sent = open_print_request(@world, parts: [ { name: "Clip", quantity: 2 } ])
      @actions.take(sent, by: @printer, expected_on: Date.current, parts: { sent.print_parts.first.id => 1 })
      told = emailed_by do
        [ Date.tomorrow, nil, Date.tomorrow ].each { |date| @actions.edit(sent, { needed_by: date }, by: @requester) }
      end
      assert_equal addresses(*(print_team - [ @printer ]), @printer, @printer, @printer), told
      assert_match "Nobody has taken 1 × Clip", email_to(@world.printer_b)
    end
  end

  test "someone on the print team isn't told about their own request" do
    with_print_queue(@world, prints_notices: "each") do
      draft = draft_print_request(@world, by: @printer)
      assert_equal addresses(*(print_team - [ @printer ])), emailed_by { @actions.submit(draft, by: @printer) }
    end
  end

  test "taken goes to the requester and followers with the date and who took it" do
    ready = -> { followed(open_print_request(@world)) }
    date = 2.days.from_now.to_date
    assert_told([ @requester, @follower ], urgent: false, ready: ready) { |sent| @actions.take(sent, by: @printer, expected_on: date) }
    with_print_queue(@world, prints_notices: "each") do
      emailed_by { @actions.take(open_print_request(@world), by: @printer, expected_on: date) }
      assert_match "Printera Example is going to print 1 × Bracket, expected #{date.strftime("%a %b %-d")}", email_to(@requester)
    end
  end

  test "a requester who takes their own request isn't told" do
    with_print_queue(@world, prints_notices: "each") do
      sent = followed(open_print_request(@world, by: @printer))
      assert_equal addresses(@follower), emailed_by { @actions.take(sent, by: @printer, expected_on: Date.current) }
    end
  end

  test "taking several parts sends one notice" do
    with_print_queue(@world, prints_notices: "each") do
      sent = open_print_request(@world, parts: [ { name: "Clip", quantity: 2 }, { name: "Bolt" } ])
      assert_equal addresses(@requester), emailed_by { @actions.take(sent, by: @printer, expected_on: Date.current) }
      assert_match "2 × Clip and 1 × Bolt", email_to(@requester)
    end
  end

  test "a new date goes to the requester and followers" do
    assert_told([ @requester, @follower ], urgent: false, ready: -> { followed_print(:taken) }) do |print|
      @actions.change_expected(print, by: @printer, on: 5.days.from_now.to_date)
    end
  end

  test "a print given back goes to the requester and followers" do
    assert_told([ @requester, @follower ], urgent: false, ready: -> { followed_print(:taken) }) { |print| @actions.give_back(print, by: @printer) }
  end

  test "a print a manager puts back also goes to the person who had it, at once" do
    with_print_queue(@world, prints_notices: "daily") do
      print = followed_print(:printing)
      assert_equal addresses(@printer), emailed_by { @actions.give_back(print, by: @world.print_manager, comment: "Needed today") }
      assert_match "you don't need to print it", email_to(@printer)
      assert_match "Needed today", email_to(@printer)
    end
    with_print_queue(@world, prints_notices: "each") do
      own = print_at(@world, :taken, print_request: open_print_request(@world, by: @printer))
      assert_equal addresses(@printer), emailed_by { @actions.give_back(own, by: @world.print_manager) }
    end
    with_print_queue(@world, prints_notices: "off") do
      print = followed_print(:taken)
      assert_empty emailed_by { @actions.give_back(print, by: @world.print_manager) }
    end
  end

  test "leaving the print team sends one notice for each request, however many prints go back" do
    with_print_queue(@world, prints_notices: "each") do
      sent = open_print_request(@world, parts: [ { name: "Clip" }, { name: "Bolt" }, { name: "Hinge" } ])
      other = open_print_request(@world, by: @world.teammate)
      prints = [ sent, other ].flat_map { |request| @actions.take(request, by: @printer, expected_on: Date.current) }
      told = emailed_by { leave_team(@printer, @world.printing) }

      assert prints.all? { |print| print.reload.given_back? }
      assert_equal addresses(@requester, @world.teammate, @printer, @printer), told
      assert_match "Clip", email_to(@requester)
      assert_match "Hinge", email_to(@requester)
      assert_equal 1, sent.events.where(action: "given_back").count
    end
  end

  test "ready goes to the requester and followers, and says where" do
    assert_told([ @requester, @follower ], urgent: true, ready: -> { followed_print(:printed) }) do |print|
      @actions.drop_off(print, by: @printer, place: print_shelf)
    end
    with_print_queue(@world) do
      print = print_at(@world, :printed)
      emailed_by { @actions.drop_off(print, by: @printer, place: print_shelf) }
      assert_match "1 × Bracket is ready to pick up (Print shelf). Look for #{print.print_request.number_text}", email_to(@requester)
    end
  end

  test "several prints dropped off together send one notice for each request" do
    with_print_queue(@world) do
      first = open_print_request(@world, parts: [ { name: "Clip" }, { name: "Bolt" } ])
      second = open_print_request(@world, by: @world.teammate)
      prints = [ first, second ].flat_map { |sent| @actions.take(sent, by: @printer, expected_on: Date.current) }
      prints.each { |print| @actions.printed(print, by: @printer) }
      assert_equal addresses(@requester, @world.teammate), emailed_by { @actions.drop_off(prints, by: @printer, place: print_shelf) }
      assert_match "1 × Clip and 1 × Bolt are ready", email_to(@requester)
    end
  end

  test "handing it over, starting, printing and picking up send nothing" do
    with_print_queue(@world, prints_notices: "each") do
      taken = followed_print(:taken)
      ready = followed_print(:ready)
      sent = emailed_by do
        @actions.start(taken, by: @printer)
        @actions.printed(taken, by: @printer)
        @actions.drop_off(taken, by: @printer, place: handed_over_place)
        @actions.collect(ready, by: @requester)
      end
      assert_empty sent
    end
  end

  test "changes asked for go to the requester and followers with the comment" do
    assert_told([ @requester, @follower ], urgent: true, ready: -> { followed(open_print_request(@world)) }) do |sent|
      @actions.ask_for_changes(sent, by: @printer, comment: "Too thin")
    end
    with_print_queue(@world) do
      emailed_by { @actions.ask_for_changes(open_print_request(@world), by: @printer, comment: "Too thin") }
      assert_match "Too thin", email_to(@requester)
    end
  end

  test "declined goes to the requester and followers, and whoever was printing it" do
    assert_told([ @requester, @follower ], urgent: true, ready: -> { followed(open_print_request(@world)) }) do |sent|
      @actions.decline(sent, by: @world.print_manager, comment: "Not for the club")
    end
    assert_told([ @requester, @follower, @printer ], urgent: true, ready: -> { followed_print(:taken).print_request }) do |sent|
      @actions.decline(sent, by: @world.print_manager, comment: "Not for the club")
      assert_match "Please stop printing it", email_to(@printer) if enqueued_emails.any?
    end
  end

  test "cancelled goes to whoever has a print of it, even one already printed" do
    ready = lambda do
      sent = followed(open_print_request(@world, parts: [ { name: "Bracket", quantity: 3 } ]))
      part = sent.print_parts.first
      @actions.take(sent, by: @printer, expected_on: Date.current, parts: { part.id => 1 })
      printed = @actions.take(sent, by: @world.printer_b, expected_on: Date.current, parts: { part.id => 1 }).first
      @actions.printed(printed, by: @world.printer_b)
      sent
    end
    assert_told([ @printer, @world.printer_b ], urgent: true, ready: ready) { |sent| @actions.cancel(sent, by: @requester) }
  end

  test "a new file version goes to whoever has a print of that part" do
    ready = lambda do
      sent = followed(open_print_request(@world, parts: [ { name: "Clip" }, { name: "Bolt" } ]))
      clip, bolt = sent.print_parts.to_a
      @actions.take(sent, by: @printer, expected_on: Date.current, parts: { clip.id => 1 })
      @actions.take(sent, by: @world.printer_b, expected_on: Date.current, parts: { bolt.id => 1 })
      clip
    end
    assert_told([ @printer ], urgent: true, ready: ready) { |part| @actions.replace_file(part, print_upload, by: @requester) }
  end

  test "a new version to be printed again also tells whoever already printed it" do
    with_print_queue(@world) do
      print = followed_print(:ready)
      sent = emailed_by { @actions.replace_file(print.print_part, print_upload, by: @requester, reprint: true) }
      assert_equal addresses(@printer), sent
      assert_match "printed again from the new file", email_to(@printer)
    end
  end

  test "an edit goes to whoever has a print of what changed, saying what" do
    ready = -> { followed_print(:taken, by: @printer).print_part }
    assert_told([ @printer ], urgent: true, ready: ready) { |part| @actions.edit_part(part, { quantity: 4 }, by: @requester) }
    assert_told([ @printer ], urgent: true, ready: ready) { |part| @actions.edit(part.print_request, { purpose: "A stand" }, by: @requester) }
    assert_told([ @printer ], urgent: true, ready: ready) { |part| @actions.add_file(part, print_upload("drawing.png"), by: @requester) }
    with_print_queue(@world) do
      part = ready.call
      emailed_by { @actions.edit_part(part, { quantity: 4 }, by: @requester) }
      assert_match "Quantity: 1 → 4", email_to(@printer)
      drawing = @actions.add_file(part, print_upload("drawing.png"), by: @requester)
      assert_equal addresses(@printer), emailed_by { @actions.remove_file(drawing, by: @requester) }
      assert_match "File removed: drawing.png", email_to(@printer)
    end
  end

  test "an edit to the request is named after the request, and one to a part after the part" do
    with_print_queue(@world) do
      sent = open_print_request(@world, title: "Camera mount", parts: [ { name: "Bracket" }, { name: "Clip" } ])
      part = sent.print_parts.first
      @actions.take(sent, by: @printer, expected_on: Date.current, parts: { part.id => 1 })
      emailed_by { @actions.edit(sent, { purpose: "A stand" }, by: @requester) }
      assert_match "Changed: Camera mount", enqueued_emails.first[1]
      assert_match "changed Camera mount", email_to(@printer)
      emailed_by { @actions.edit_part(part, { note: "Slowly" }, by: @requester) }
      assert_match "Changed: Bracket", enqueued_emails.first[1]
    end
  end

  test "a problem goes to whoever printed it, with the comment and what happens next" do
    assert_told([ @printer ], urgent: true, ready: -> { followed_print(:ready) }) do |print|
      @actions.problem(print, by: @requester, comment: "Holes too small")
    end
    with_print_queue(@world) do
      emailed_by { @actions.problem(print_at(@world, :ready), by: @requester, comment: "Holes too small", fix: :design) }
      assert_match "Holes too small", email_to(@printer)
      assert_match "The design is being fixed", email_to(@printer)
      own = print_at(@world, :ready, print_request: open_print_request(@world, by: @printer))
      assert_empty emailed_by { @actions.problem(own, by: @printer, comment: "Warped") }
    end
  end

  test "a comment goes to the requester, followers and whoever has a print, but not its writer" do
    everyone = [ @requester, @follower, @printer ]
    assert_told(everyone, urgent: false, ready: -> { followed_print(:taken).print_request }) do |sent|
      @actions.comment(sent, by: @world.teammate, comment: "Nice")
    end
    with_print_queue(@world, prints_notices: "each") do
      sent = followed_print(:taken).print_request
      everyone.each do |writer|
        assert_equal addresses(*(everyone - [ writer ])), emailed_by { @actions.comment(sent, by: writer, comment: "Nice") }
      end
    end
  end

  test "each person's own choice counts, not only the site's" do
    with_print_queue(@world) do
      with_choices(@requester => :each, @follower => :off) do
        print = followed_print(:printed)
        assert_equal addresses(@requester), emailed_by { @actions.drop_off(print, by: @printer, place: print_shelf) }
        sent = followed(open_print_request(@world))
        assert_equal addresses(@requester), emailed_by { @actions.take(sent, by: @printer, expected_on: Date.current) }
      end
    end
  end

  test "a follower who can't see the request any more isn't told" do
    with_print_queue(@world) do
      print = followed_print(:printed)
      leave_team(@follower, @world.robotics)
      assert_equal addresses(@requester), emailed_by { @actions.drop_off(print, by: @printer, place: print_shelf) }
    end
  end

  test "what people typed is escaped" do
    with_print_queue(@world, prints_notices: "each") do
      sent = open_print_request(@world, parts: [ { name: "<b>Clip</b>", quantity: 2 } ], title: "<i>Arm</i>", purpose: "<script>x</script>")
      assert_no_match(/<b>|<i>|<script>/, email_to(@printer))
      print = @actions.take(sent, by: @printer, expected_on: Date.current).first
      @actions.comment(sent, by: @world.teammate, comment: "<img src=x>")
      @actions.edit(sent, { purpose: "<u>new</u>" }, by: @requester)
      @actions.give_back(print, by: @world.print_manager, comment: "<img src=x>")
      enqueued_emails.each { |_, _, body| assert_no_match(/<b>|<i>|<u>|<script>|<img/, body) }
    end
  end

  test "nothing goes to people without a login" do
    with_print_queue(@world) do
      print = followed_print(:printed)
      @follower.update_columns(user_id: nil)
      assert_equal addresses(@requester), emailed_by { @actions.drop_off(print, by: @printer, place: print_shelf) }
    end
  end

  test "nothing is sent while the feature is off" do
    print_request = with_print_queue(@world) { open_print_request(@world) }
    with_print_queue(@world, feature_print_queue: "false", prints_notices: "each") do
      assert_empty emailed_by { PrintNotices.new.submitted(print_request) }
      assert_empty emailed_by { PrintQueue::EventNotices.handle(print_request.events.first) }
    end
  end

  test "a notice that fails doesn't undo the change" do
    with_print_queue(@world, prints_notices: "each") do
      sent = open_print_request(@world)
      original = PrintNotices.instance_method(:taken)
      PrintNotices.define_method(:taken) { |*, **| raise "no mail today" }
      @actions.take(sent, by: @printer, expected_on: Date.current)
      assert_equal 1, sent.reload.print_jobs.count
    ensure
      PrintNotices.define_method(:taken, original)
    end
  end
end
