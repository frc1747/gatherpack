require "application_system_test_case"
require_relative "../support/checklists_world"

# The old records list's "select_all" box ticks every record, and follows the
# records ticked and cleared by hand.
class HousekeepingSelectAllTest < ApplicationSystemTestCase
  include Warden::Test::Helpers
  include ChecklistsWorld

  setup do
    Capybara.app_host = "http://localhost"
    Capybara.always_include_port = true
    build_checklists_world
    @events = [ "Kickoff", "Banquet" ].map do |name|
      Event.create!(name: name, event_type: event_types(:one), team: @club,
        start_time: 2.years.ago, end_time: 2.years.ago + 2.hours)
    end
  end

  teardown do
    Capybara.app_host = nil
    Warden.test_reset!
  end

  test "the all box follows the records ticked and cleared" do
    with_settings(feature_checklists: "true", feature_housekeeping: "true") do
      login_as person(:admin).user
      visit housekeeping_list_path(:events, older: { mode: "" })

      check "select_all"
      @events.each { |event| assert_field "select_#{event.id}", checked: true }
      uncheck "select_#{@events.first.id}"
      assert_field "select_all", checked: false
      assert evaluate_script("document.getElementById('select_all').indeterminate")

      all("input[name='ids[]']").each { |box| box.set(false) }
      all("input[name='ids[]']").each { |box| box.set(true) }
      assert_field "select_all", checked: true
      assert_not evaluate_script("document.getElementById('select_all').indeterminate")
    end
  end
end
