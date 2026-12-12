require "test_helper"

class OauthRateLimitsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  REDIRECT_URI = "https://client.example.com/callback".freeze

  setup do
    host! "localhost"
    AuthenticationRateLimits.store = ActiveSupport::Cache::MemoryStore.new
    @user = User.create!(email: "oauth-member@example.com", password: "Password1!")
    Person.create!(user: @user, first_name: "Test", last_name: "Member")
    @client = OauthApplication.create!(name: "Client", redirect_uri: REDIRECT_URI, scopes: "user_read", confidential: true)
  end

  teardown do
    AuthenticationRateLimits.store = nil
  end

  test "token requests from one address are throttled after 20 a minute" do
    statuses = 21.times.map do
      post oauth_token_path, params: bad_token_params
      response.status
    end

    assert_equal [ 401 ] * 20 + [ 429 ], statuses
    assert_oauth_error
  end

  test "revocation requests are throttled after 20 a minute, refused clients included" do
    statuses = 21.times.map do
      post oauth_revoke_path, params: { token: "guess", client_id: @client.uid, client_secret: "wrong" }
      response.status
    end

    assert_equal [ 403 ] * 20 + [ 429 ], statuses
    assert_oauth_error
  end

  test "introspection requests are throttled after 20 a minute" do
    statuses = 21.times.map do
      post oauth_introspect_path, params: { token: "guess", client_id: @client.uid, client_secret: "wrong" }
      response.status
    end

    assert_equal [ 401 ] * 20 + [ 429 ], statuses
    assert_oauth_error
  end

  test "token info requests are throttled after 20 a minute" do
    statuses = 21.times.map do
      get oauth_token_info_path, headers: { "Authorization" => "Bearer guess" }
      response.status
    end

    assert_equal [ 401 ] * 20 + [ 429 ], statuses
    assert_oauth_error
  end

  test "signed-out authorization requests are throttled after 30 a minute" do
    statuses = 31.times.map do
      get oauth_authorization_path, params: authorization_params
      response.status
    end

    assert_equal [ 302 ] * 30 + [ 429 ], statuses
  end

  test "a throttled authorization request in any format gets the error page" do
    30.times { get oauth_authorization_path, params: authorization_params }

    [
      [ "#{oauth_authorization_path}.json", {} ],
      [ "#{oauth_authorization_path}.xml", {} ],
      [ oauth_authorization_path, { "Accept" => "application/json" } ],
      [ oauth_authorization_path, { "Accept" => "text/plain" } ]
    ].each do |path, headers|
      get path, params: authorization_params, headers: headers

      assert_response :too_many_requests, "#{path} #{headers}"
      assert_equal "text/html", response.media_type, "#{path} #{headers}"
      assert_equal "60", response.headers["Retry-After"]
      assert_select "pre", /Too many requests/
    end
  end

  test "a throttled signed-out authorization request stores nowhere to return to" do
    30.times { get oauth_authorization_path, params: authorization_params }
    assert session[:user_return_to].present?, "precondition: an allowed request stores where to come back to"

    path = oauth_authorization_path
    reset!
    host! "localhost"
    get path, params: authorization_params

    assert_response :too_many_requests
    assert_nil session[:user_return_to]
  end

  test "showing, granting and denying authorization share one limit" do
    sign_in @user

    10.times do
      get oauth_authorization_path, params: authorization_params
      assert_response :success
      post oauth_authorization_path, params: authorization_params
      assert_response :redirect
      delete oauth_authorization_path, params: authorization_params
      assert_response :redirect
    end

    assert_no_difference -> { Doorkeeper::AccessGrant.count } do
      post oauth_authorization_path, params: authorization_params
    end
    assert_response :too_many_requests
    assert_select "pre", /Too many requests/
    assert_nil response.location
  end

  test "each endpoint has its own limit" do
    21.times { post oauth_token_path, params: bad_token_params }
    assert_response :too_many_requests

    post oauth_revoke_path, params: { token: "guess", client_id: @client.uid, client_secret: "wrong" }
    assert_response :forbidden
    post oauth_introspect_path, params: { token: "guess", client_id: @client.uid, client_secret: "wrong" }
    assert_response :unauthorized
    get oauth_token_info_path
    assert_response :unauthorized
    get oauth_authorization_path, params: authorization_params
    assert_response :redirect
  end

  test "another address isn't affected" do
    21.times { post oauth_token_path, params: bad_token_params }
    assert_response :too_many_requests

    post oauth_token_path, params: bad_token_params, env: { "REMOTE_ADDR" => "203.0.113.7" }
    assert_response :unauthorized
  end

  test "the limit lifts after a minute" do
    21.times { post oauth_token_path, params: bad_token_params }
    assert_response :too_many_requests

    travel 61.seconds do
      post oauth_token_path, params: bad_token_params
      assert_response :unauthorized
    end
  end

  test "an authorization code flow with PKCE completes under the limits" do
    verifier = SecureRandom.urlsafe_base64(48)
    challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
    pkce = authorization_params.merge(code_challenge: challenge, code_challenge_method: "S256")
    sign_in @user

    get oauth_authorization_path, params: pkce
    assert_response :success
    post oauth_authorization_path, params: pkce
    code = Rack::Utils.parse_query(URI.parse(response.location).query)["code"]
    sign_out :user

    post oauth_token_path, params: { grant_type: "authorization_code", code: code, client_id: @client.uid,
                                     client_secret: @client.plaintext_secret, redirect_uri: REDIRECT_URI,
                                     code_verifier: verifier }

    assert_response :success
    assert response.parsed_body["access_token"].present?
  end

  private

  def bad_token_params
    { grant_type: "client_credentials", client_id: @client.uid, client_secret: "wrong" }
  end

  def authorization_params
    { client_id: @client.uid, redirect_uri: REDIRECT_URI, response_type: "code", scope: "user_read", state: "s" }
  end

  def assert_oauth_error
    assert_equal "temporarily_unavailable", response.parsed_body["error"]
    assert_match "Too many requests", response.parsed_body["error_description"]
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_equal "60", response.headers["Retry-After"]
  end
end
