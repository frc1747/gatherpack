require "test_helper"
require_relative "../support/settings_test_helper"

class ContentSecurityPolicyEnforceTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include SettingsTestHelper

  test "the setting is a site boolean, off by default" do
    setting = Settings.get(:csp_enforce)

    assert_equal :boolean, setting.setting_type
    assert_equal "false", setting.default_value
    assert_equal "Site Settings", setting.group
    assert_equal "Enforce content security policy", setting.name
    assert_equal "Browsers block scripts and styles the policy doesn't allow; turn on after checking the browser console on the main screens.", setting.description
  end

  test "with the setting off, pages only report the policy" do
    with_settings(csp_enforce: "false") do
      each_page { assert_report_only }
    end
  end

  test "with the setting on, pages enforce the same policy" do
    reported = with_settings(csp_enforce: "false") do
      get new_user_session_path
      without_nonce(response.headers["Content-Security-Policy-Report-Only"])
    end

    with_settings(csp_enforce: "true") do
      each_page do
        assert_enforced
        assert_equal reported, without_nonce(response.headers["Content-Security-Policy"])
      end
    end
  end

  test "changing the setting applies to the next response" do
    with_settings(csp_enforce: "false") do
      get new_user_session_path
      assert_report_only

      Settings[:csp_enforce] = "true"
      get new_user_session_path
      assert_enforced

      Settings[:csp_enforce] = "false"
      get new_user_session_path
      assert_report_only
    end
  end

  test "a signed-out redirect follows the setting too" do
    with_settings(csp_enforce: "true") do
      get person_path(people(:one))

      assert_response :redirect
      assert response.headers["Content-Security-Policy"].present?
      assert_nil response.headers["Content-Security-Policy-Report-Only"]
    end
  end

  private

  # The sign-in page, a signed-in page in the main layout and the kiosk layout.
  def each_page
    get new_user_session_path
    assert_response :success
    yield

    sign_in users(:one)
    get person_path(people(:one))
    assert_response :success
    yield

    users(:one).update!(kiosk: true)
    get time_kiosk_path
    assert_response :success
    yield
  end

  def assert_report_only
    assert_nil response.headers["Content-Security-Policy"]
    assert_nonce response.headers["Content-Security-Policy-Report-Only"]
  end

  def assert_enforced
    assert_nil response.headers["Content-Security-Policy-Report-Only"]
    assert_nonce response.headers["Content-Security-Policy"]
  end

  def assert_nonce(policy)
    assert policy.present?, "No policy header"
    nonce = css_select("meta[name=csp-nonce]").first&.[]("content")
    assert nonce.present?, "No csp-nonce meta tag"
    assert_includes policy, "'nonce-#{nonce}'"
    css_select("script").each do |script|
      assert_equal nonce, script["nonce"], "Script without the nonce: #{script.to_html.truncate(120)}"
    end
  end

  def without_nonce(policy)
    policy.gsub(/'nonce-[^']+'/, "'nonce'")
  end
end
