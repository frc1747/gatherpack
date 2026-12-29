require "test_helper"
require "support/print_queue_world"

class PrintQueue::RecipientsTest < ActiveSupport::TestCase
  include PrintQueueWorld

  setup { @world = build_print_queue_world }

  test "the print team, its managers, and who follows and holds" do
    with_print_queue(@world) do
      assert_equal [ @world.printer_a, @world.printer_b, @world.print_manager, @world.resin_printer ].sort_by(&:id), PrintQueue::Recipients.print_team.sort_by(&:id)
      assert_equal [ @world.print_manager ], PrintQueue::Recipients.managers

      print = print_at(@world, :taken)
      print_request = print.print_part.print_request
      PrintQueue::Actions.follow(print_request, by: @world.follower)
      assert_equal [ @world.requester, @world.follower ], PrintQueue::Recipients.requester_and_followers(print_request.reload)
      assert_equal [ @world.printer_a ], PrintQueue::Recipients.holders(print_request)
      assert_equal [ @world.printer_a ], PrintQueue::Recipients.holders(print.print_part)

      leave_team(@world.follower, @world.robotics)
      assert_equal [ @world.requester ], PrintQueue::Recipients.requester_and_followers(print_request.reload)
      leave_team(@world.print_manager, @world.printing)
      assert_equal [ @world.club_manager ], PrintQueue::Recipients.managers
      leave_team(@world.club_manager, @world.club)
      assert_includes PrintQueue::Recipients.managers, @world.admin
    end
  end

  test "settings read back, with a safe answer for nonsense" do
    with_print_queue(@world) do
      assert_equal @world.printing, PrintQueue::Config.print_team
      assert_equal [ @world.robotics ], PrintQueue::Config.requester_teams
      assert_equal :daily, PrintQueue::Config.notices
      assert_equal 12, PrintQueue::Config.keep_files_months
    end
    with_print_queue(@world, prints_notices: "shout", prints_keep_files_months: "0", prints_requesters: "#{@world.robotics.id}\n#{@world.club.id}") do
      assert_equal :daily, PrintQueue::Config.notices
      assert_nil PrintQueue::Config.keep_files_months
      assert_equal 2, PrintQueue::Config.requester_teams.size
    end
    with_print_queue(@world, prints_keep_files_months: "") { assert_nil PrintQueue::Config.keep_files_months }
  end

  test "a reminder goes once for an occasion, and again for a new one" do
    with_print_queue(@world) do
      print = print_at(@world, :taken)
      print_request = print.print_part.print_request
      remind = ->(detail, told: 1, print: nil) { PrintNoticeMark.once(print_request, :late, detail, print: print) { told } }

      assert_equal 0, remind.("Monday", told: 0)
      assert_equal [ 1, 0, 1 ], [ remind.("Monday"), remind.("Monday"), remind.("Tuesday") ]
      assert_equal [ 1, 0 ], [ remind.("Tuesday", print: print), remind.("Tuesday", print: print) ]
    end
  end
end
