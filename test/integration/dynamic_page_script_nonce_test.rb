require "test_helper"
require_relative "../support/settings_test_helper"

class DynamicPageScriptNonceTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include SettingsTestHelper

  setup do
    @page = Page.create!(title: "Report", content: "<div id=\"report\"><script>run()</script></div>", viewer: "user", editor: "admin", dynamic: true)
    sign_in users(:one)
  end

  test "a dynamic page's script carries the nonce in the response's policy" do
    { "false" => "Content-Security-Policy-Report-Only", "true" => "Content-Security-Policy" }.each do |enforce, header|
      with_settings(csp_enforce: enforce) { get page_path(@page) }

      assert_response :success
      nonce = response.headers[header][/'nonce-([^']+)'/, 1]
      assert nonce.present?, "No nonce in #{header}"
      assert_equal nonce, css_select("#report script").first["nonce"]
    end
  end
end
