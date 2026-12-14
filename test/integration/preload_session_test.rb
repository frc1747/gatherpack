require "test_helper"

class PreloadSessionTest < ActionDispatch::IntegrationTest
  PASSWORD = "Password1!"
  PRELOAD = { "X-Sec-Purpose" => "prefetch" }.freeze
  KEY = Rails.application.config.session_options[:key]

  setup do
    host! "localhost"
    @admin = User.create!(email: "admin@example.com", password: PASSWORD, admin: true)
    @person = Person.create!(user: @admin, first_name: "Ada", last_name: "Admin")
  end

  test "a preload sends no session cookie, and the same page opened normally does" do
    sign_in_and_settle

    get people_path, headers: PRELOAD
    assert_response :success
    refute session_cookie_sent?

    get people_path, headers: { "Sec-Purpose" => "prefetch;prerender" }
    assert_response :success
    refute session_cookie_sent?

    get people_path
    assert_response :success
    assert session_cookie_sent?
  end

  test "a message survives a preload that started before it and finished after it" do
    sign_in_and_settle
    before = cookies[KEY]

    patch person_path(@person), params: { person: { first_name: "Adele" } }
    assert_response :redirect
    message = flash[:notice]
    assert message.present?, "precondition: saving leaves a message"
    after = cookies[KEY]

    # The preload carries the cookie from before the save; the browser then
    # keeps whichever cookie arrived last.
    cookies[KEY] = before
    get people_path, headers: PRELOAD
    cookies[KEY] = after unless session_cookie_sent?

    get person_path(@person)
    assert_select ".alert", text: /#{Regexp.escape(message)}/
  end

  test "opening only preloaded pages keeps a session from timing out" do
    sign_in_and_settle
    step = PreloadSession::REFRESH_AFTER + 1.second

    with_session_timeout(step * 2) do
      start = Time.current
      1.upto(4) do |count|
        travel_to start + (step * count) do
          get people_path, headers: PRELOAD
          assert_response :success
          assert session_cookie_sent?
        end
      end
    end
  end

  test "a preload after a timeout still signs the session out" do
    sign_in_and_settle

    with_session_timeout(1.second) do
      travel 2.seconds do
        get people_path, headers: PRELOAD
        assert_response :redirect
        assert session_cookie_sent?
      end
    end
  end

  test "a preload that uses up a message saves that" do
    sign_in_and_settle
    patch person_path(@person), params: { person: { first_name: "Adele" } }
    message = flash[:notice]

    get person_path(@person), headers: PRELOAD
    assert_select ".alert", text: /#{Regexp.escape(message)}/
    assert session_cookie_sent?

    get person_path(@person)
    assert_select ".alert", text: /#{Regexp.escape(message)}/, count: 0
  end

  test "a signed-out preload keeps the page's script nonce" do
    get new_user_session_path, headers: PRELOAD

    assert_response :success
    assert session_cookie_sent?
  end

  private

  # Signed in, with the sign-in message shown and the page's nonce stored.
  def sign_in_and_settle
    post user_session_path, params: { user: { email: @admin.email, password: PASSWORD } }
    assert_redirected_to root_path
    2.times { get people_path }
    assert_response :success
  end

  def session_cookie_sent?
    Array(response.headers["Set-Cookie"]).flat_map(&:lines).any? { |cookie| cookie.start_with?("#{KEY}=") }
  end

  # Devise's class-level setting, so the test doesn't depend on the real one.
  def with_session_timeout(duration)
    previous = User.timeout_in
    User.timeout_in = duration
    yield
  ensure
    User.timeout_in = previous
  end
end
