require "application_system_test_case"
require_relative "../support/settings_test_helper"

class DynamicPageScriptsTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers
  include SettingsTestHelper

  setup do
    @restore_settings = SettingsTestHelper.apply(csp_enforce: "true")
    content = <<~ERB
      <p id="report">waiting</p>
      <script>document.getElementById("report").textContent = "ran"</script>
    ERB
    @page = Page.create!(title: "Report", content: content, viewer: "user", editor: "admin", dynamic: true)
    sign_in users(:one)
  end

  teardown { @restore_settings&.call }

  test "a dynamic page's inline script runs with the policy enforced" do
    visit page_path(@page)

    assert_selector "#report", text: "ran"
    assert_empty policy_violations
  end

  private
    def policy_violations
      page.driver.browser.logs.get(:browser).map(&:message).grep(/Content Security Policy/i)
    end
end
