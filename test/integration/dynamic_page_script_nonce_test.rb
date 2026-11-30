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
      with_settings(csp_enforce: enforce, pages_escape_output: "true") { get page_path(@page) }

      assert_response :success
      nonce = response.headers[header][/'nonce-([^']+)'/, 1]
      assert nonce.present?, "No nonce in #{header}"
      assert_equal nonce, css_select("#report script").first["nonce"]
    end
  end

  test "with pages_escape_output off, a dynamic page's script has no nonce" do
    with_settings(pages_escape_output: "false") { get page_path(@page) }

    assert_response :success
    assert_nil css_select("#report script").first["nonce"]
  end
end
