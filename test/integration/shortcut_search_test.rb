require "test_helper"

class ShortcutSearchTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    host! "localhost"
    user = User.create!(email: "member@example.com", password: "Password1!")
    person = Person.create!(user: user, first_name: "Mina", last_name: "Member")
    Membership.create!(person: person, team: teams(:one))

    # Created out of update order, so neither sort direction passes by accident.
    create_shortcut("Calendar", updated_at: 2.days.ago)
    create_shortcut("Attendance", updated_at: 3.days.ago)
    create_shortcut("Budget", updated_at: 1.day.ago)
    create_shortcut("Another team's calendar", updated_at: 1.hour.ago, team: teams(:two))
    # The fixtures' shortcuts would only get in the way of the order.
    Shortcut.where(name: "MyString").delete_all

    sign_in user
  end

  test "sorts the list by last update" do
    get shortcuts_path, params: { q: { s: "updated_at desc" } }

    assert_response :success
    assert_equal [ "Budget", "Calendar", "Attendance" ], listed_names

    get shortcuts_path, params: { q: { s: "updated_at asc" } }

    assert_response :success
    assert_equal [ "Attendance", "Calendar", "Budget" ], listed_names
  end

  test "searches the list by name among the shortcuts the member can see" do
    get shortcuts_path, params: { q: { name_cont: "alendar" } }

    assert_response :success
    assert_equal [ "Calendar" ], listed_names
  end

  test "ignores searches and sorts on anything else" do
    [ { not_allowed_eq: "x" }, { color_eq: "x" }, { team_name_cont: "x" }, { s: "not_allowed desc" }, { s: "team_name asc" } ].each do |query|
      get shortcuts_path, params: { q: query }

      assert_response :success, "expected #{query.inspect} to be ignored"
      assert_equal [ "Attendance", "Budget", "Calendar" ], listed_names.sort, "expected #{query.inspect} to be ignored"
    end
  end

  private
    def create_shortcut(name, updated_at:, team: teams(:one))
      Shortcut.create!(name: name, icon: "list", team: team, target: "https://example.com", color: "#3788d8", updated_at: updated_at)
    end

    def listed_names
      css_select("#shortcuts .card-header a").map { |link| link.text.strip }
    end
end
