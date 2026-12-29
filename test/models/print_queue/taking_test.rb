require "test_helper"
require "support/print_queue_world"

class PrintQueue::TakingTest < ActiveSupport::TestCase
  include PrintQueueWorld

  setup do
    @world = build_print_queue_world
    @tomorrow = Date.current + 1
  end

  def take(print_request, by: @world.printer_a, **options)
    PrintQueue::Actions.take(print_request, by: by, expected_on: @tomorrow, **options)
  end

  def two_parts
    open_print_request(@world, parts: [ { name: "Bracket", quantity: 3 }, { name: "Clip", quantity: 2 } ])
  end

  test "take takes everything still to print, one print for each part" do
    with_print_queue(@world) do
      print_request = two_parts
      prints = take(print_request)

      assert_equal [ [ "Bracket", 3 ], [ "Clip", 2 ] ], prints.map { |print| [ print.print_part.name, print.quantity ] }
      assert prints.all? { |print| print.taken? && print.person == @world.printer_a && print.expected_on == @tomorrow }
      assert_empty PrintRequest.to_take
      event = print_request.events.last
      assert_equal "taken", event.action
      assert_equal prints.sort_by(&:id), event.prints.sort_by(&:id)
    end
  end

  test "take some takes a quantity of each, by id or neat id" do
    with_print_queue(@world) do
      print_request = two_parts
      bracket, clip = print_request.print_parts.to_a
      take(print_request, parts: { bracket.id => "2", clip.to_param => "0" })

      assert_equal [ 1, 2 ], print_request.reload.print_parts.map(&:still_to_print)
      assert_equal "Being printed (2 of 5 taken)", print_request.state_words
      assert_equal [ print_request ], PrintRequest.to_take.to_a

      take(print_request, by: @world.printer_b)
      assert_equal 0, print_request.reload.still_to_print
      assert_equal "Being printed", print_request.state_words
    end
  end

  test "nobody takes more than is left, and they're shown what is" do
    with_print_queue(@world) do
      print_request = two_parts
      bracket = print_request.print_parts.first
      take(print_request, parts: { bracket.id => 2 })

      assert_refused(/Someone just took this. Still to print: 1 × Bracket and 2 × Clip./) { take(print_request, by: @world.printer_b, parts: { bracket.id => 2 }) }
      take(print_request, by: @world.printer_b)
      assert_refused(/Nothing is left to take/) { take(print_request) }
      assert_refused(/Nothing is left to take/) { take(print_request, parts: { bracket.id => 1 }) }
    end
  end

  test "refuses quantities, dates and parts that make no sense" do
    with_print_queue(@world) do
      print_request = two_parts
      bracket = print_request.print_parts.first
      other = two_parts.print_parts.first

      [ { bracket.id => -1 }, { bracket.id => "lots" }, { bracket.id => "" }, {} ].each do |parts|
        assert_refused(/Choose how many/) { take(print_request, parts: parts) }
      end
      assert_refused { take(print_request, parts: { other.id => 1 }) }
      [ nil, "", "soon", "9" * 200 ].each do |date|
        assert_refused(/Say when/) { PrintQueue::Actions.take(print_request, by: @world.printer_a, expected_on: date) }
      end
      assert_refused(/today or a later/) { PrintQueue::Actions.take(print_request, by: @world.printer_a, expected_on: Date.yesterday.iso8601) }
      assert_empty PrintJob.all
    end
  end

  test "only the print team takes, their own requests included" do
    with_print_queue(@world) do
      print_request = two_parts
      [ @world.requester, @world.admin, @world.club_manager, @world.guardian, nil ].each do |person|
        assert_refused(/Only the print team/) { take(print_request, by: person) }
      end
      own = open_print_request(@world, by: @world.printer_a)
      assert_equal 1, take(own).size
    end
  end

  test "a print can go on the group's printer or your own, not someone else's or a retired one" do
    with_print_queue(@world) do
      group = Printer.create!(name: "Shop")
      own = Printer.create!(name: "Mine", owner: @world.printer_a, model: "Mk4")
      theirs = Printer.create!(name: "Theirs", owner: @world.printer_b)
      retired = Printer.create!(name: "Old", active: false)

      assert_equal group, take(open_print_request(@world), printer: group).first.printer
      assert_equal own, take(open_print_request(@world), printer: own).first.printer
      [ theirs, retired ].each { |printer| assert_refused(/printers/) { take(open_print_request(@world), printer: printer) } }
      assert_equal [ own, group ].sort_by(&:id), Printer.usable_by(@world.printer_a).sort_by(&:id)
    end
  end

  test "a printer marked not now takes no new prints, except from its owner" do
    with_print_queue(@world) do
      group = Printer.create!(name: "Shop")
      own = Printer.create!(name: "Mine", owner: @world.printer_a, taking_prints: false)
      print = take(open_print_request(@world), printer: group).first
      group.update!(taking_prints: false)

      assert_equal [ own ], Printer.usable_by(@world.printer_a).to_a
      assert_empty Printer.usable_by(@world.printer_b)
      assert_refused(/Shop isn't taking prints now/) { take(open_print_request(@world), printer: group) }
      assert_equal own, take(open_print_request(@world), printer: own).first.printer
      PrintQueue::Actions.start(print, by: @world.printer_a)
      assert print.reload.printing?
    end
  end

  test "giving back returns the parts to the queue" do
    with_print_queue(@world) do
      print = print_at(@world, :printing, quantity: 4)
      assert_refused { PrintQueue::Actions.give_back(print, by: @world.printer_b) }
      assert_refused { PrintQueue::Actions.give_back(print, by: @world.requester) }

      PrintQueue::Actions.give_back(print, by: @world.printer_a)
      assert print.reload.given_back?
      assert_equal 4, print.print_part.still_to_print
      assert_refused { PrintQueue::Actions.give_back(print, by: @world.printer_a) }
    end
  end

  test "a manager can put back any print that isn't finished" do
    with_print_queue(@world) do
      [ @world.print_manager, @world.club_manager, @world.admin ].each do |manager|
        print = print_at(@world, :taken)
        PrintQueue::Actions.give_back(print, by: manager, comment: "It's been a week")
        assert print.reload.given_back?
        assert_equal [ @world.printer_a ], print.print_part.print_request.events.last.print_people
      end
      assert_refused(/isn't finished/) { PrintQueue::Actions.give_back(print_at(@world, :ready), by: @world.print_manager) }
    end
  end

  test "a manager can put back a printed one that never turned up; whoever has it can't" do
    with_print_queue(@world) do
      print = print_at(@world, :printed, quantity: 2)
      assert_refused(/isn't finished/) { PrintQueue::Actions.give_back(print, by: @world.printer_a) }
      assert_refused(/isn't finished/) { PrintQueue::Actions.give_back(print, by: nil) }
      assert_refused { PrintQueue::Actions.give_back(print, by: @world.printer_b) }

      PrintQueue::Actions.give_back(print, by: @world.print_manager)
      assert print.reload.given_back?
      assert_equal 2, print.print_part.reload.still_to_print
      event = print.print_part.print_request.events.last
      assert_equal [ @world.print_manager, [ @world.printer_a ] ], [ event.actor, event.print_people ]
    end
  end

  test "the queue is in order: do first, then needed by with blanks last, then oldest" do
    with_print_queue(@world) do
      no_rush = open_print_request(@world)
      later = open_print_request(@world, needed_by: Date.current + 9)
      sooner = open_print_request(@world, needed_by: Date.current + 2)
      newest = open_print_request(@world)
      first = open_print_request(@world)
      draft_print_request(@world)
      PrintQueue::Actions.set_do_first(first, by: @world.print_manager)

      assert_equal [ first, sooner, later, no_rush, newest ], PrintRequest.to_take.to_a
      assert_refused { PrintQueue::Actions.set_do_first(newest, by: @world.printer_a) }
    end
  end
end
