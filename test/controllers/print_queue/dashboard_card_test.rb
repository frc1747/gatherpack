require "test_helper"
require "support/print_queue_world"

# The classic dashboard's 3D Printing card.
class PrintQueue::DashboardCardTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include PrintQueueWorld

  CARD = "#my-3d-prints".freeze

  setup do
    host! "localhost"
    @world = build_print_queue_world
    @actions = PrintQueue::Actions
  end

  def see_dashboard(person)
    sign_in person.user
    get root_path
    assert_response :success
  end

  test "a requester sees what's waiting for them and their open requests" do
    with_print_queue(@world) do
      ready = print_at(@world, :ready)
      sent_back = open_print_request(@world, title: "Arm")
      @actions.ask_for_changes(sent_back, by: @world.printer_a, comment: "Too thin <b>here</b>")
      see_dashboard(@world.requester)

      assert_select CARD do
        assert_select "a[href=?]", new_print_queue_request_path, text: "New request"
        assert_select "form[action=?] input[name='ids[]'][value=?]", collect_print_queue_prints_path, ready.to_param
        assert_select "button", text: "Got it"
        assert_select "small", text: /Ready: Print shelf/
        assert_select "a[href=?]", print_queue_request_path(sent_back), text: "Update"
        assert_select "small", text: "Too thin <b>here</b>"
        assert_select "small", text: "Ready to pick up"
        assert_select "a", text: "Open To print", count: 0
      end
    end
  end

  test "someone who prints sees their late prints and how many are waiting" do
    with_print_queue(@world) do
      print_at(@world, :taken, expected_on: Date.current)
      2.times { open_print_request(@world) }
      travel 1.day do
        see_dashboard(@world.printer_a)
        assert_select CARD do
          assert_select "strong", text: "1 3D print past the date you gave"
          assert_select "span", text: "2 waiting for someone"
          assert_select "a[href=?]", print_queue_prints_path, text: "Open To print", count: 2
        end
      end
    end
  end

  test "there's no card for people who can't ask, or while the feature is off" do
    with_print_queue(@world) do
      see_dashboard(@world.guardian)
      assert_select CARD, count: 0
    end
    with_print_queue(@world, feature_print_queue: "false") do
      see_dashboard(@world.requester)
      assert_select CARD, count: 0
    end
  end

  test "the number of queries doesn't grow with the number of requests" do
    with_print_queue(@world) do
      person = @world.printer_a
      add = lambda do
        print_at(@world, :ready, print_request: open_print_request(@world, by: person))
        print_at(@world, :taken, by: person)
        @actions.ask_for_changes(open_print_request(@world, by: person), by: @world.printer_b, comment: "Hm")
        open_print_request(@world, by: person)
      end
      count = lambda do
        queries = 0
        ActiveSupport::Notifications.subscribed(->(*, payload) { queries += 1 unless payload[:name] == "SCHEMA" }, "sql.active_record") { see_dashboard(person) }
        queries
      end

      add.call
      count.call # fills what the first page load looks up once
      few = count.call
      4.times { add.call }
      assert_equal few, count.call
    end
  end
end
