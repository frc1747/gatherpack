require "test_helper"
require_relative "../support/settings_test_helper"

class SecurityHeadersTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include SettingsTestHelper

  # Report-only is the csp_enforce setting's default, and dev and test share
  # storage/settings.pstore.
  setup { @restore_settings = SettingsTestHelper.apply(csp_enforce: "false") }
  teardown { @restore_settings&.call }

  test "the sign-in page sends the security policies" do
    get new_user_session_path

    assert_response :success
    assert_security_policies
  end

  test "a signed-in profile page sends the security policies" do
    sign_in users(:one)

    get person_path(people(:one))

    assert_response :success
    assert_security_policies
  end

  test "the time kiosk sends the security policies" do
    users(:one).update!(kiosk: true)
    sign_in users(:one)

    get time_kiosk_path

    assert_response :success
    assert_security_policies
  end

  # Turbo keeps the document it loaded first, and the browser holds that
  # document to its own response's nonce, so later pages in the session use it.
  test "a session keeps its nonce, and a new session gets a new one" do
    get new_user_session_path
    first = script_nonce
    assert_match(/\A[A-Za-z0-9+\/]{22}==\z/, first)

    get new_user_session_path
    assert_equal first, script_nonce

    reset!
    get new_user_session_path
    assert_not_equal first, script_nonce
  end

  # A Turbo form that signs someone in (sign-up, password reset) stays in the
  # document it started in, which holds to the signed-out nonce.
  test "signing in keeps the session's nonce" do
    users(:one).update!(password: "correct-horse-1", password_confirmation: "correct-horse-1")
    get new_user_session_path
    signed_out = script_nonce

    post user_session_path, params: { user: { email: users(:one).email, password: "correct-horse-1" } }
    assert_response :redirect
    get person_path(people(:one))

    assert_response :success
    assert_equal signed_out, script_nonce
  end

  test "signing in again from the remember-me cookie keeps the session's nonce" do
    get new_user_session_path
    signed_out = script_nonce

    cookies["remember_user_token"] = remember_me_cookie(users(:one))
    get person_path(people(:one))

    assert_response :success
    assert_equal signed_out, script_nonce
  end

  test "a response that can't carry the page's scripts doesn't start a session" do
    each_stateless_request(before: -> { reset! }) do |name|
      assert_nil response.headers["Set-Cookie"], "#{name} (#{response.status}) set a cookie"
      assert response.headers["Content-Security-Policy-Report-Only"].present?, "#{name} sent no policy"
    end
  end

  test "a response that can't carry the page's scripts doesn't load the session it was sent" do
    host! "localhost"
    get new_user_session_path
    assert cookies[session_key].present?

    each_stateless_request do |name|
      # The webhook's controller callbacks read a session they're sent anyway.
      next if name == "POST a webhook"

      assert_nil response.headers["Set-Cookie"], "#{name} (#{response.status}) set a cookie"
    end
  end

  test "a page that asks for the nonce before reading the session gets the session's nonce" do
    get new_user_session_path
    signed_out = script_nonce
    session_cookie = cookies[session_key]

    # with_routing starts a new browser session.
    with_routing do |routes|
      routes.draw { get "nonce_first" => "security_headers_test/nonce_first#show" }
      cookies[session_key] = session_cookie
      get "/nonce_first"

      assert_response :success
      assert_equal signed_out, response.body
      assert_equal signed_out, script_nonce
    end
  end

  # Each person on a shared browser gets their own nonce, so one person can't
  # read a nonce from the page and have it work in the next person's session.
  test "signing out gives the session a new nonce" do
    sign_in users(:one)
    get person_path(people(:one))
    signed_in = script_nonce

    delete destroy_user_session_path
    follow_redirect! while response.redirect?

    assert_equal new_user_session_path, path
    assert script_nonce.present?
    assert_not_equal signed_in, script_nonce
  end

  test "people signing in one after another on the same browser get different nonces" do
    nonces = [ users(:one), users(:two) ].map do |user|
      user.update!(password: "correct-horse-1", password_confirmation: "correct-horse-1")
      post user_session_path, params: { user: { email: user.email, password: "correct-horse-1" } }
      assert_response :redirect
      get person_path(user.person)
      assert_response :success
      script_nonce.tap { delete destroy_user_session_path }
    end

    assert_not_equal(*nonces)
  end

  test "a session that times out gets a new nonce" do
    sign_in users(:one)
    get person_path(people(:one))
    signed_in = script_nonce

    travel(users(:one).timeout_in + 1.minute) do
      get person_path(people(:one))
      follow_redirect! while response.redirect?
    end

    assert_equal new_user_session_path, path
    assert script_nonce.present?
    assert_not_equal signed_in, script_nonce
  end

  private

  def assert_security_policies
    assert_nil response.headers["Content-Security-Policy"], "The policy should only report for now"

    policy = response.headers["Content-Security-Policy-Report-Only"]
    assert policy.present?, "No Content-Security-Policy-Report-Only header"

    directives = policy.split(";").to_h { |directive| directive.strip.split(" ", 2) }
    assert_equal "'self'", directives["default-src"]
    assert_equal "'none'", directives["object-src"]
    assert_equal "'self'", directives["base-uri"]
    assert_equal "'self'", directives["frame-ancestors"]
    assert_includes directives["script-src"], "'nonce-#{script_nonce}'"
    assert_not_includes directives["script-src"], "'unsafe-inline'"

    assert_select "meta[name=csp-nonce][content=?]", script_nonce
    css_select("script").each do |script|
      assert_equal script_nonce, script["nonce"], "Script without the nonce: #{script.to_html.truncate(120)}"
    end

    assert_nil response.headers["Feature-Policy"], "The legacy Feature-Policy header should not be sent"
    permissions = response.headers["Permissions-Policy"]
    assert permissions.present?, "No Permissions-Policy header"
    assert_includes permissions, "camera=(self)"
    %w[microphone geolocation usb payment].each do |feature|
      assert_includes permissions, "#{feature}=()"
    end
  end

  # Requests to endpoints that answer with data, not a page.
  def each_stateless_request(before: nil)
    gateway = gateway_stripe_gateways(:with_secret)
    {
      "GET /up" => -> { get rails_health_check_path },
      "GET /manifest.json" => -> { get pwa_manifest_path(format: :json) },
      "GET /.well-known/oauth-protected-resource" => -> { get "/.well-known/oauth-protected-resource" },
      "POST /mcp" => -> { post "/mcp", params: { jsonrpc: "2.0", id: 1, method: "ping" }.to_json, headers: { "Content-Type" => "application/json" } },
      "POST a webhook" => -> { post "/gateways/#{gateway.to_param}/webhook", params: "{}", headers: { "CONTENT_TYPE" => "application/json" } }
    }.each do |name, request|
      before&.call
      host! "localhost"
      request.call
      yield name
    end
  end

  def session_key
    Rails.application.config.session_options[:key]
  end

  # The cookie Devise sets for "Remember me", for a request with no signed-in user.
  def remember_me_cookie(user)
    user.remember_me!
    jar = ActionDispatch::Request.new(Rails.application.env_config.merge("HTTP_HOST" => "www.example.com")).cookie_jar
    jar.signed["remember_user_token"] = User.serialize_into_cookie(user)
    jar["remember_user_token"]
  end

  def script_nonce
    policy = response.headers["Content-Security-Policy-Report-Only"].to_s
    policy[/'nonce-([^']+)'/, 1] || css_select("meta[name=csp-nonce]").first&.[]("content")
  end

  # A page whose view asks for the nonce before anything reads the session.
  class NonceFirstController < ActionController::Base
    def show
      render inline: "<%= content_security_policy_nonce %>", layout: false
    end
  end
end
