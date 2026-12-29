require "test_helper"
require "support/print_queue_world"
require "support/print_notices_helper"

# The 3D Printing section of a summary, and the feature's own daily email.
class PrintQueue::DigestTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include PrintQueueWorld
  include PrintNoticesHelper

  setup do
    @world = build_print_queue_world
    @requester = @world.requester
    @printer = @world.printer_a
    @actions = PrintQueue::Actions
  end

  def digest(person, since: 1.day.ago)
    PrintQueue::Current.reset
    PrintQueue::Digest.new(person, since: since)
  end

  test "the print team reads of new requests still waiting, not their own or ones they were emailed about" do
    with_print_queue(@world) do
      sent = open_print_request(@world, needed_by: 10.days.from_now.to_date)
      open_print_request(@world, by: @printer)
      open_print_request(@world, needed_by: Date.tomorrow)
      print_at(@world, :taken, by: @world.printer_b)

      assert_equal [ sent ], digest(@printer).new_requests
      assert_match "Requester Example", digest(@printer).body
      assert_empty digest(@requester).new_requests
      assert_empty digest(@printer, since: 1.minute.from_now).new_requests
    end
  end

  test "a request edited to be needed soon was emailed at once, so it isn't in the summary; one that was put off isn't either" do
    with_print_queue(@world) do
      sent = open_print_request(@world)
      @actions.edit(sent, { needed_by: Date.current }, by: @requester)
      @actions.edit(sent, { needed_by: Date.tomorrow }, by: @requester)
      urgent = open_print_request(@world, needed_by: Date.tomorrow)
      @actions.edit(urgent, { needed_by: 10.days.from_now.to_date }, by: @requester)

      later = open_print_request(@world)
      @actions.edit(later, { needed_by: 10.days.from_now.to_date }, by: @requester)

      assert_equal [ later ], digest(@printer).new_requests
    end
  end

  test "an edit nobody could be told about at once leaves the request in the summary" do
    with_print_queue(@world) do
      sent = open_print_request(@world)
      with_choices(@world.people.index_with(:off)) { @actions.edit(sent, { needed_by: Date.current }, by: @requester) }
      assert_equal [ sent ], digest(@printer).new_requests
    end
  end

  test "a request the needed-soon reminder already told the print team about isn't new too" do
    with_print_queue(@world) do
      sent = open_print_request(@world, needed_by: Date.current + 4)
      travel 1.day do
        assert_equal [ sent ], digest(@printer, since: 2.days.ago).new_requests
        assert_equal 1, PrintQueue::Reminders.needed_soon
        assert_empty digest(@printer, since: 2.days.ago).new_requests
      end
    end
  end

  test "a request sent again says so" do
    with_print_queue(@world) do
      sent = open_print_request(@world)
      @actions.ask_for_changes(sent, by: @world.printer_b, comment: "Too thin")
      @actions.resubmit(sent, by: @requester)
      assert_match "sent again by Requester Example", digest(@printer).body
    end
  end

  test "the requester and followers read what happened, and what's happening now" do
    with_print_queue(@world) do
      sent = open_print_request(@world)
      @actions.follow(sent, by: @world.follower)
      print = @actions.take(sent, by: @printer, expected_on: Date.current).first
      @actions.change_expected(print, by: @printer, on: Date.tomorrow)
      2.times { @actions.comment(sent, by: @world.teammate, comment: "Nice") }

      [ @requester, @world.follower ].each do |person|
        body = digest(person).body
        assert_match "Printera Example took 1 × Bracket, expected #{Date.current.strftime("%a %b %-d")}", body
        assert_match "new date for 1 × Bracket, expected #{Date.tomorrow.strftime("%a %b %-d")}", body
        assert_match "2 new comments", body
        assert_match "Now: Being printed", body
      end
      assert_match "2 new comments", digest(@printer).body
      assert_no_match "took", digest(@printer).body
      assert_empty digest(@world.builder)
    end
  end

  test "it leaves out what someone was already emailed about, and what they did" do
    with_print_queue(@world) do
      print = print_at(@world, :taken, print_request: open_print_request(@world, by: @printer))
      @actions.comment(print.print_request, by: @printer, comment: "Mine")
      @actions.give_back(print, by: @world.print_manager)
      assert_empty digest(@printer)

      ready = print_at(@world, :printed, by: @world.printer_b)
      travel 2.days do
        @actions.drop_off(ready, by: @world.printer_b, place: print_shelf)
        assert_empty digest(@requester)
      end
    end
  end

  test "a follower who can't see the request any more reads nothing about it" do
    with_print_queue(@world) do
      sent = open_print_request(@world)
      @actions.follow(sent, by: @world.follower)
      @actions.comment(sent, by: @requester, comment: "Hello")
      assert_not_empty digest(@world.follower).changes
      leave_team(@world.follower, @world.robotics)
      assert_empty digest(@world.follower)
    end
  end

  test "what people typed is escaped" do
    with_print_queue(@world) do
      sent = open_print_request(@world, title: "<b>Arm</b>", parts: [ { name: "<i>Clip</i>" } ])
      assert_no_match(/<b>/, digest(@printer).body)
      @actions.take(sent, by: @printer, expected_on: Date.current)
      assert_no_match(/<b>|<i>/, digest(@requester).body)
    end
  end

  test "without Summaries, each person whose choice is a summary gets the feature's own daily email" do
    with_print_queue(@world) do
      sent = open_print_request(@world)
      @actions.comment(sent, by: @world.teammate, comment: "Nice")
      with_choices(@world.printer_b => :weekly, @world.print_manager => :off, @world.resin_printer => :each) do
        assert_equal addresses(@requester, @printer, @world.printer_b), emailed_by { PrintQueue::DigestJob.perform_now }
        assert_match "New 3D print requests", email_to(@printer)
      end
    end
  end

  test "the feature's own email goes to each person once a day, and again after one that failed" do
    with_print_queue(@world) do
      sent = open_print_request(@world)
      original = PrintNotices.instance_method(:digest)
      PrintNotices.define_method(:digest) { |*| raise "no mail today" }
      assert_equal 0, PrintQueue::Reminders.digest
      PrintNotices.define_method(:digest, original)

      team = addresses(@printer, @world.printer_b, @world.print_manager, @world.resin_printer)
      assert_equal team, emailed_by { PrintQueue::DigestJob.perform_now }
      assert_empty emailed_by { PrintQueue::DigestJob.perform_now }
      # Nothing for the requester this morning doesn't use up their day.
      @actions.comment(sent, by: @world.teammate, comment: "Nice")
      assert_equal addresses(@requester), emailed_by { PrintQueue::DigestJob.perform_now }

      travel 1.day do
        open_print_request(@world)
        assert_includes emailed_by { PrintQueue::DigestJob.perform_now }, @printer.user.email
      end
    ensure
      PrintNotices.define_method(:digest, original)
    end
  end

  test "nobody gets an empty summary" do
    with_print_queue(@world) { assert_empty emailed_by { PrintQueue::DigestJob.perform_now } }
  end

  test "Summaries carries the section when it's on" do
    with_print_queue(@world) do
      open_print_request(@world)
      with_summaries(handles: true) { assert_empty emailed_by { PrintQueue::DigestJob.perform_now } }
    end
  end

  test "the section is registered with Summaries, so choices are read as they're set" do
    skip "Summaries isn't on this branch" unless defined?(GatherPack::Digests)

    entry = GatherPack::Digests[PrintQueue::Config::DIGEST_KEY]
    with_print_queue(@world, feature_digests: "true") do
      assert_equal :daily, entry.delivery
      assert_equal :daily, PrintQueue::Config.delivery_for(@requester)
      NoticePreference.create!(person: @requester, key: "print_queue", delivery: "each")
      assert_equal :each, PrintQueue::Config.delivery_for(@requester)

      open_print_request(@world)
      PrintQueue::Current.reset
      assert_match "New 3D print requests", GatherPack::Digests.daily_content(@printer, since: 1.day.ago)
      assert_nil GatherPack::Digests.daily_content(@world.builder, since: 1.day.ago)
    end
  end
end
