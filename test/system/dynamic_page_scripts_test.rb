require "application_system_test_case"
require_relative "../support/settings_test_helper"

class DynamicPageScriptsTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers
  include SettingsTestHelper

  setup do
    @restore_settings = SettingsTestHelper.apply(csp_enforce: "true", pages_escape_output: "true")
    content = <<~ERB
      <p id="report">waiting</p>
      <script>
        window.reportRuns = (window.reportRuns || 0) + 1
        document.getElementById("report").textContent = "ran " + window.reportRuns
      </script>
    ERB
    @page = Page.create!(title: "Report", content: content, viewer: "user", editor: "admin", dynamic: true)
    sign_in users(:one)
    # The browser's log lasts the whole run; start from an empty one.
    visit person_path(people(:one))
    policy_violations
  end

  teardown { @restore_settings&.call }

  test "a dynamic page's inline script runs with the policy enforced" do
    visit page_path(@page)

    assert_selector "#report", text: "ran 1"
    assert_empty policy_violations
  end

  test "a dynamic page's inline script runs after a Turbo visit" do
    visit person_path(people(:one))
    execute_script("window.sameDocument = true; Turbo.visit(arguments[0])", page_path(@page))

    assert_selector "#report", text: "ran 1"
    assert evaluate_script("window.sameDocument"), "Turbo loaded a new document"
    assert_empty policy_violations
  end

  test "a dynamic page's inline script runs again when Turbo restores it" do
    visit page_path(@page)
    assert_selector "#report", text: "ran 1"
    execute_script("window.sameDocument = true; Turbo.visit(arguments[0])", person_path(people(:one)))
    assert_current_path person_path(people(:one))

    go_back
    assert_selector "#report", text: "ran 2"
    go_forward
    assert_current_path person_path(people(:one))
    go_back

    assert_selector "#report", text: "ran 3"
    assert evaluate_script("window.sameDocument"), "Turbo loaded a new document"
    assert_empty policy_violations
  end

  private
    def policy_violations
      page.driver.browser.logs.get(:browser).map(&:message).grep(/Content Security Policy/i)
    end
end
