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

  test "with the setting on, the OAuth consent screen enforces the policy" do
    application = OauthApplication.create!(name: "Client App", redirect_uri: "https://one.example.com/callback", scopes: "user_read")
    sign_in users(:one)

    with_settings(csp_enforce: "true") do
      get oauth_authorization_path(client_id: application.uid, redirect_uri: "https://one.example.com/callback", response_type: "code", scope: "user_read")

      assert_response :success
      assert_enforced
    end
  end

  test "with the setting on, a response halted before the app's own callbacks enforces the policy" do
    sign_in users(:one)

    with_settings(csp_enforce: "true", feature_mcp: "false") do
      # Devise's require_no_authentication redirects a signed-in person.
      get new_user_session_path
      assert_response :redirect
      assert_enforced_header

      # The MCP call log's prepended 404 while MCP is off.
      get mcp_calls_path
      assert_response :not_found
      assert_enforced_header
    end
  end

  test "with the setting on, a signed-out request Devise turns away enforces the policy" do
    with_settings(csp_enforce: "true") do
      get edit_user_registration_path

      assert_response :redirect
      assert_enforced_header
    end
  end

  # Not an ApplicationController, which every app controller's authorization
  # check covers.
  class ReportOnlyController < ActionController::Base
    content_security_policy_report_only

    def show
      render plain: "ok"
    end
  end

  test "a controller's own report-only choice still wins" do
    with_routing do |routes|
      routes.draw { get "report_only" => "content_security_policy_enforce_test/report_only#show" }

      with_settings(csp_enforce: "true") { get "/report_only" }

      assert_response :success
      assert_nil response.headers["Content-Security-Policy"]
      assert response.headers["Content-Security-Policy-Report-Only"].present?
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

  def assert_enforced_header
    assert response.headers["Content-Security-Policy"].present?, "No Content-Security-Policy header"
    assert_nil response.headers["Content-Security-Policy-Report-Only"]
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
