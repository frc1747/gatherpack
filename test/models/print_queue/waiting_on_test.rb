require "test_helper"
require "support/print_queue_world"

class PrintQueue::WaitingOnTest < ActiveSupport::TestCase
  include PrintQueueWorld

  setup { @world = build_print_queue_world }

  def waiting(person)
    PrintQueue::Current.reset
    PrintQueue::WaitingOn.for(person)
  end

  def kinds(person)
    waiting(person).todos.map(&:kind)
  end

  test "a request sent back is a row for its requester, with the comment" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      PrintQueue::Actions.follow(print_request, by: @world.follower)
      PrintQueue::Actions.ask_for_changes(print_request, by: @world.printer_a, comment: "Too thin")

      row = waiting(@world.requester).todos.sole
      assert_equal [ :update, print_request, "Too thin" ], [ row.kind, row.print_request, row.comment ]
      [ @world.follower, @world.printer_a, @world.teammate, @world.guardian ].each { |person| assert_empty kinds(person) }
    end
  end

  test "ready prints are a row for the requester and followers, saying where" do
    with_print_queue(@world) do
      print = print_at(@world, :ready)
      PrintQueue::Actions.follow(print.print_part.print_request, by: @world.follower)

      [ @world.requester, @world.follower ].each do |person|
        row = waiting(person).todos.sole
        assert_equal [ :collect, 1, [ "Print shelf" ] ], [ row.kind, row.count, row.places ]
      end
      assert_empty kinds(@world.printer_a)
      assert_empty kinds(@world.teammate)
    end
  end

  test "late prints are one row for whoever has them" do
    with_print_queue(@world) do
      2.times { print_at(@world, :taken, expected_on: Date.current) }
      assert_empty kinds(@world.printer_a)

      travel 2.days do
        row = waiting(@world.printer_a).todos.sole
        assert_equal [ :overdue, 2 ], [ row.kind, row.count ]
        assert_empty kinds(@world.printer_b)
      end
    end
  end

  test "a design being fixed is a row for the requester" do
    with_print_queue(@world) do
      print = print_at(@world, :ready)
      PrintQueue::Actions.problem(print, by: @world.requester, comment: "Holes", fix: :design)

      assert_equal [ :fix ], kinds(@world.requester)
      assert_equal 0, waiting(@world.printer_a).waiting_count
    end
  end

  test "their prints come soonest first; the count waiting is for the print team" do
    with_print_queue(@world) do
      later = print_at(@world, :taken, expected_on: Date.current + 5)
      sooner = print_at(@world, :printed, expected_on: Date.current + 1)
      print_at(@world, :ready)
      2.times { open_print_request(@world) }

      assert_equal [ sooner, later ], waiting(@world.printer_a).mine_to_print
      assert_equal 2, waiting(@world.printer_b).waiting_count
      assert_equal 2, waiting(@world.admin).waiting_count
      assert_equal 0, waiting(@world.teammate).waiting_count
      assert_equal 0, waiting(nil).waiting_count
      assert_empty waiting(nil).todos
    end
  end

  test "active requests are their own and followed ones not over" do
    with_print_queue(@world) do
      draft = draft_print_request(@world)
      sent = open_print_request(@world)
      PrintQueue::Actions.cancel(open_print_request(@world), by: @world.requester)
      PrintQueue::Actions.follow(sent, by: @world.follower)

      assert_equal [ draft, sent ].sort_by(&:id), waiting(@world.requester).active_requests.sort_by(&:id)
      assert_equal [ sent ], waiting(@world.follower).active_requests
      leave_team(@world.follower, @world.robotics)
      assert_empty waiting(@world.follower).active_requests
    end
  end

  test "the number of queries doesn't grow with the number of requests" do
    with_print_queue(@world) do
      add = lambda do
        print_at(@world, :ready, by: @world.printer_a)
        print_at(@world, :taken, by: @world.printer_a, print_request: open_print_request(@world, by: @world.printer_a))
        sent_back = open_print_request(@world, by: @world.printer_a, parts: [ { name: "Clip" }, { name: "Bolt" } ])
        PrintQueue::Actions.ask_for_changes(sent_back, by: @world.printer_b, comment: "Hm")
      end
      count = lambda do
        [ @world.requester, @world.printer_a ].sum do |person|
          fresh = waiting(Person.find(person.id))
          queries = 0
          ActiveSupport::Notifications.subscribed(->(*, payload) { queries += 1 unless payload[:name] == "SCHEMA" }, "sql.active_record") do
            fresh.todos
            fresh.waiting_count
            fresh.active_requests.each(&:state_words)
            fresh.mine_to_print.each { |print| [ print.identifier_name, print.from_old_version?, print.print_part.print_request.number_text ] }
          end
          queries
        end
      end

      add.call
      few = count.call
      4.times { add.call }
      assert_equal few, count.call
    end
  end
end
