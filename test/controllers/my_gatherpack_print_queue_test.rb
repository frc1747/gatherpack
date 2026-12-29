require "test_helper"
require "support/print_queue_world"

# The 3D print queue on the My GatherPack home page: the to-dos, the print
# team's count and Your 3D prints.
class MyGatherpackPrintQueueTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include PrintQueueWorld

  setup do
    host! "localhost"
    @world = build_print_queue_world
  end

  def home(**settings, &block)
    with_print_queue(@world, feature_my_gatherpack: "true", **settings, &block)
  end

  def visit_home(person)
    PrintQueue::Current.reset
    sign_in person.user
    get root_path
    assert_response :success
  end

  def row_titles
    css_select("[data-home-column=todo] .mg-row-title").map { |title| title.text.squish }
  end

  def assert_no_rows(*people)
    people.each do |person|
      visit_home person
      assert_empty row_titles, "#{person.first_name} has a to-do"
      assert_select "h1", text: /all caught up/
    end
  end

  test "a request sent back is an Update row for its requester only, with the comment shortened" do
    home do
      print_request = open_print_request(@world, title: "Gearbox")
      PrintQueue::Actions.follow(print_request, by: @world.follower)
      PrintQueue::Actions.ask_for_changes(print_request, by: @world.printer_a, comment: "This wall's too thin to print. " * 10)

      visit_home @world.requester
      assert_equal [ "Gearbox" ], row_titles
      assert_select "[data-home-column=todo] .mg-row" do
        assert_select "a.btn[href=?]", print_queue_request_path(print_request), text: "Update"
        assert_select ".mg-row-detail", text: /\AThis wall's too thin to print\..*\.\.\.\z/
      end
      assert_select "h1", text: /You have 1 thing to do/

      assert_no_rows @world.follower, @world.printer_a, @world.teammate, @world.guardian
    end
  end

  test "the classic dashboard's card gives way to Home" do
    home do
      open_print_request(@world, title: "Gearbox")
      visit_home @world.requester
      assert_select "#my-3d-prints", count: 0
      assert_select ".mg-row-title", text: "Gearbox"
    end
    with_print_queue(@world, feature_my_gatherpack: "false") do
      visit_home @world.requester
      assert_select "#my-3d-prints", text: /Gearbox/
      assert_select ".mg-row", count: 0
    end
  end

  test "text people type is escaped" do
    home do
      ready = print_at(@world, :ready, title: "<b>Ready</b>").print_part.print_request
      sent_back = open_print_request(@world, title: "<b>Back</b>")
      PrintQueue::Actions.ask_for_changes(sent_back, by: @world.printer_a, comment: "<i>Thin</i>")

      visit_home @world.requester
      assert_equal [ sent_back, ready ].map(&:title).sort, row_titles.sort
      assert_select ".mg-row b, .mg-row i:not([class])", count: 0
      assert_select ".mg-row-detail", text: "<i>Thin</i>"
    end
  end

  test "a design to fix is an Update row for the requester only" do
    home do
      print = print_at(@world, :ready, title: "Gearbox")
      print_request = print.print_part.print_request
      PrintQueue::Actions.follow(print_request, by: @world.follower)
      PrintQueue::Actions.problem(print, by: @world.requester, comment: "Holes too small", fix: :design)

      visit_home @world.requester
      assert_equal [ "Gearbox" ], row_titles
      assert_select "[data-home-column=todo] .mg-row" do
        assert_select "a.btn[href=?]", print_queue_request_path(print_request), text: "Update"
        assert_select ".mg-row-detail", text: "1 part waiting for a new file"
      end

      assert_no_rows @world.follower, @world.printer_a, @world.teammate, @world.guardian
    end
  end

  test "ready prints are one Got it row for the requester and followers, saying where" do
    home do
      print_request = open_print_request(@world, title: "Gearbox", parts: [ { name: "Gear", quantity: 2 }, { name: "Shaft", quantity: 1 } ])
      PrintQueue::Actions.follow(print_request, by: @world.follower)
      prints = PrintQueue::Actions.take(print_request, by: @world.printer_a, expected_on: Date.current)
      prints.each { |print| PrintQueue::Actions.printed(print, by: @world.printer_a) }
      PrintQueue::Actions.drop_off(prints, by: @world.printer_a, place: print_shelf)

      [ @world.requester, @world.follower ].each do |person|
        visit_home person
        assert_equal [ "Gearbox" ], row_titles
        assert_select "[data-home-column=todo] .mg-row" do
          assert_select ".mg-row-title a[href=?]", print_queue_request_path(print_request)
          assert_select ".mg-row-detail", text: "Ready: Print shelf · #{print_request.number_text}"
          assert_select "form button", text: "Got it"
        end
        assert_select "h1", text: /You have 1 thing to do/
      end
      assert_no_rows @world.printer_a, @world.teammate, @world.guardian

      visit_home @world.follower
      post css_select("[data-home-column=todo] form").sole["action"], headers: { "Referer" => root_url }
      assert_redirected_to root_url
      assert prints.all? { |print| print.reload.collected? }
      assert print_request.reload.done?
      assert_no_rows @world.requester, @world.follower
    end
  end

  test "late prints are one row for whoever has them" do
    home do
      prints = Array.new(2) { print_at(@world, :taken, expected_on: Date.current) }
      assert_no_rows @world.printer_a

      # Not time travel: a jump of days would also sign people out.
      prints.each { |print| print.update_columns(expected_on: 2.days.ago) }
      visit_home @world.printer_a
      assert_equal [ "2 3D prints past the date you gave" ], row_titles
      assert_select "a.btn[href=?]", print_queue_prints_path, text: /Open To print/
      assert_select "h1", text: /You have 1 thing to do/

      assert_no_rows @world.printer_b, @world.print_manager, @world.requester
    end
  end

  test "to-dos sort by date with blanks last, whichever their button" do
    home do
      print_at(@world, :ready, title: "No date")
      sent_back = open_print_request(@world, title: "Later", needed_by: 10.days.from_now.to_date)
      PrintQueue::Actions.ask_for_changes(sent_back, by: @world.printer_a, comment: "Too thin")
      print_at(@world, :ready, title: "Sooner", needed_by: 2.days.from_now.to_date)

      visit_home @world.requester
      assert_equal [ "Sooner", "Later", "No date" ], row_titles
      assert_select "h1", text: /3 things to do/
    end
  end

  test "requests waiting for someone are a side block for the print team, not a to-do" do
    home do
      assert_nil PrintRequest.to_take.first
      visit_home @world.printer_a
      assert_select "[data-home-section=print_queue_waiting]", count: 0

      2.times { open_print_request(@world) }
      [ @world.printer_a, @world.resin_printer, @world.print_manager, @world.admin ].each do |person|
        visit_home person
        assert_select "[data-home-section=print_queue_waiting]" do
          assert_select "p", text: "2 waiting for someone"
          assert_select "a.btn[href=?]", print_queue_prints_path, text: "Open To print"
        end
        assert_empty row_titles
        assert_select "h1", text: /all caught up/
      end

      [ @world.requester, @world.teammate, @world.guardian ].each do |person|
        visit_home person
        assert_select "[data-home-section=print_queue_waiting]", count: 0
      end
    end
  end

  test "Your 3D prints lists the five most recent open requests and leaves the heading's count alone" do
    home do
      7.times { |index| open_print_request(@world, title: "Request #{index}").update_columns(updated_at: (10 - index).hours.ago) }
      draft_print_request(@world, title: "A draft")
      print_at(@world, :collected, title: "Finished")

      visit_home @world.requester
      assert_select "[data-home-section=your_3d_prints]" do
        assert_equal [ "A draft", "Request 6", "Request 5", "Request 4", "Request 3" ], css_select("[data-home-section=your_3d_prints] .mg-row-title").map { |title| title.text.squish }
        assert_select ".mg-row-detail", text: "Waiting for someone to print it", count: 4
        assert_select "a[href=?]", print_queue_requests_path(show: "mine"), text: "My requests", count: 1
        assert_select "a.btn[href=?]", new_print_queue_request_path, text: "New request"
      end
      assert_select "h1", text: /all caught up/

      visit_home @world.teammate
      assert_select "[data-home-section=your_3d_prints] .mg-row", count: 0
    end
  end

  test "Your 3D prints offers New request to anyone who can ask, and nothing to anyone else" do
    home do
      visit_home @world.teammate
      assert_select "[data-home-section=your_3d_prints]" do
        assert_select "[data-prints-none]", text: /No open requests\./
        assert_select "a.btn", text: "New request"
      end

      visit_home @world.guardian
      assert_select "[data-home-section=your_3d_prints]", count: 0
    end
  end

  test "someone who can't ask any more still sees their open request, without New request" do
    home do
      open_print_request(@world, title: "Gearbox")
      leave_team(@world.requester, @world.robotics)

      visit_home @world.requester
      assert_select "[data-home-section=your_3d_prints]" do
        assert_select ".mg-row-title", text: "Gearbox"
        assert_select "a.btn", count: 0
      end
    end
  end

  test "nothing shows with either feature off" do
    home do
      print_at(@world, :ready)
      open_print_request(@world)
    end

    [ { feature_print_queue: "false" }, { feature_my_gatherpack: "false" } ].each do |off|
      home(**off) do
        [ @world.requester, @world.printer_a ].each do |person|
          visit_home person
          assert_select ".mg-row", count: 0
          assert_select "[data-home-section=your_3d_prints], [data-home-section=print_queue_waiting]", count: 0
        end
      end
    end
  end

  test "the number of queries doesn't grow with the number of requests" do
    home do
      add = lambda do |number|
        number.times do |index|
          print_at(@world, :ready, title: "Ready #{index}")
          print_at(@world, :taken, by: @world.requester, expected_on: Date.current)
          PrintQueue::Actions.ask_for_changes(open_print_request(@world), by: @world.printer_a, comment: "Too thin")
          open_print_request(@world)
        end
      end
      join_team(@world.requester, @world.printing)

      add.call(2)
      travel 2.days do
        # The first request after sign_in gets the user from the test helper.
        visit_home @world.requester
        few = queries_for { get root_path }
        assert_equal 5, row_titles.size

        add.call(6)
        PrintJob.taken.update_all(expected_on: 1.day.ago)
        get root_path
        many = queries_for { get root_path }
        assert_equal 17, row_titles.size
        assert_select "[data-home-section=print_queue_waiting] p", text: "8 waiting for someone"

        assert_operator many, :<=, few
      end
    end
  end
end
