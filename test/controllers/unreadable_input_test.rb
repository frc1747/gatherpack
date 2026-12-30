require "test_helper"

# Requests carrying input the app can't read (an id from no known model, a
# tampered signature, a NUL byte, a search Ransack can't build) get a refusal
# or have the bad part ignored, never a server error.
class UnreadableInputTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    host! "localhost"

    @robotics = Team.create!(name: "Robotics", team_type: team_types(:one))

    @admin_user = User.create!(email: "admin@example.com", password: "Password1!", admin: true)
    @admin = Person.create!(user: @admin_user, first_name: "Ada", last_name: "Admin")

    @member_user = User.create!(email: "member@example.com", password: "Password1!")
    @member = Person.create!(user: @member_user, first_name: "Sam", last_name: "Student", bio: "Builds robots")
    Membership.create!(person: @member, team: @robotics)
  end

  # --- neat ids -----------------------------------------------------------

  test "a note on an id from no known model is refused for someone who may not post it" do
    sign_in @member_user

    assert_no_difference -> { CalendarNote.count } do
      post calendar_notes_path, params: { calendar_note: note_params(noteable_nid: "bogus_x") }
    end
    assert_redirected_to root_path
  end

  test "a note on an id from no known model shows the form again with the error" do
    sign_in @admin_user

    assert_no_difference -> { CalendarNote.count } do
      post calendar_notes_path, params: { calendar_note: note_params(noteable_nid: "bogus_x") }
    end
    assert_response :unprocessable_entity
    assert_includes response.body, "doesn&#39;t match any record"
  end

  test "a manager giving a card to an id that matches no one sees the form again" do
    manager_user = User.create!(email: "manager@example.com", password: "Password1!")
    manager = Person.create!(user: manager_user, first_name: "Mary", last_name: "Manager")
    Membership.create!(person: manager, team: @robotics, manager: true)
    sign_in manager_user

    [ "per_doesnotexist", "bogus_x" ].each do |nid|
      assert_no_difference -> { Token.count } do
        post tokens_path, params: { token: { value: "454545", tokenable_nid: nid } }
      end
      assert_response :unprocessable_entity
    end
  end

  test "a card for an id that matches no one is reported before a duplicate value" do
    Token.create!(value: "464646", tokenable: @member)
    sign_in @admin_user

    post tokens_path, params: { token: { value: "464646", tokenable_nid: "bogus_x" } }

    assert_response :unprocessable_entity
  end

  # --- signatures ---------------------------------------------------------

  test "a tampered avatar id is refused and leaves the person as they were" do
    sign_in @admin_user

    patch person_path(@member), params: { person: { first_name: "Changed", avatar: "garbage--signed-id" } },
      headers: { "Referer" => edit_person_url(@member) }

    assert_redirected_to edit_person_url(@member)
    assert_equal "That request couldn't be read.", flash[:alert]
    @member.reload
    assert_equal "Sam", @member.first_name
    assert_not @member.avatar.attached?
  end

  test "a tampered avatar id in a JSON request is a 422" do
    sign_in @admin_user

    patch person_path(@member, format: :json), params: { person: { avatar: "garbage--signed-id" } }

    assert_response :unprocessable_entity
  end

  test "a tampered avatar id is a 422 for a client that prefers JSON" do
    sign_in @admin_user

    patch person_path(@member), params: { person: { avatar: "garbage--signed-id" } },
      headers: { "Accept" => "application/json, text/html" }

    assert_response :unprocessable_entity
    assert_not @member.reload.avatar.attached?
  end

  test "a tampered avatar id sent by a Turbo form goes back with the message" do
    sign_in @admin_user

    patch person_path(@member), params: { person: { avatar: "garbage--signed-id" } },
      headers: { "Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml", "Referer" => edit_person_url(@member) }

    assert_redirected_to edit_person_url(@member)
    assert_equal "That request couldn't be read.", flash[:alert]
  end

  # --- NUL bytes ----------------------------------------------------------

  test "a NUL byte in the sign-in email gets the normal refusal" do
    post user_session_path, params: { user: { email: "nobody@example.com", password: "wrong" } }
    refusal = response.status

    post user_session_path, params: { user: { email: "a\u0000b@example.com", password: "wrong" } }

    assert_equal refusal, response.status
    assert_includes response.body, "Invalid"
  end

  test "a search with a NUL byte still lists people" do
    sign_in @admin_user

    get "/people?q[first_name_cont]=S%00am"

    assert_response :success
    assert_includes response.body, "Student"
  end

  test "a NUL byte is left out of a saved text field" do
    sign_in @admin_user

    patch person_path(@member), params: { person: { bio: "a\u0000b" } }

    assert_equal "ab", @member.reload.bio
  end

  test "a value with a bad encoding beside a NUL in the sign-in email is no server error" do
    post user_session_path, params: "junk=%FF%00&user[email]=a%00b%40example.com&user[password]=wrong",
      headers: { "CONTENT_TYPE" => "application/x-www-form-urlencoded" }

    assert_operator response.status, :<, 500
  end

  test "a NUL byte in a multipart sign-in gets the normal refusal" do
    refusal = normal_sign_in_refusal
    boundary = "NorthwindBoundary"
    body = [ [ "user[email]", "a\u0000b@example.com" ], [ "user[password]", "wrong" ] ].map do |name, value|
      "--#{boundary}\r\nContent-Disposition: form-data; name=\"#{name}\"\r\n\r\n#{value}\r\n"
    end.join + "--#{boundary}--\r\n"

    post user_session_path, params: body, headers: { "CONTENT_TYPE" => "multipart/form-data; boundary=#{boundary}" }

    assert_equal refusal, response.status
    assert_includes response.body, "Invalid"
  end

  test "a NUL byte in a sign-in form with no length gets the normal refusal" do
    refusal = normal_sign_in_refusal

    post user_session_path, params: "user[email]=a%00b%40example.com&user[password]=wrong",
      headers: { "CONTENT_TYPE" => "application/x-www-form-urlencoded", "Transfer-Encoding" => "chunked" },
      env: { "CONTENT_LENGTH" => nil }

    assert_equal refusal, response.status
    assert_includes response.body, "Invalid"
  end

  test "a webhook body is not parsed ahead of the rate limit" do
    gateway = gateway_stripe_gateways(:with_secret)
    store = ActiveSupport::Cache::MemoryStore.new
    limiter = GatewaysController.cache_store
    limiter.define_singleton_method(:increment) { |*args, **options| store.increment(*args, **options) }

    begin
      120.times { post webhook_gateway_url(gateway), params: "{}", headers: { "CONTENT_TYPE" => "application/json" } }

      # Unreadable JSON: parsing it first would raise instead of refusing.
      post webhook_gateway_url(gateway), params: "{", headers: { "CONTENT_TYPE" => "application/json" }
      assert_response :too_many_requests
      assert_nil request.get_header("action_dispatch.request.request_parameters")
    ensure
      limiter.singleton_class.remove_method(:increment)
    end
  end

  test "an inbound email with a NUL byte is stored byte for byte" do
    raw = "From: someone@example.com\r\nTo: receipts@example.com\r\nSubject: Hi\r\n\r\nA\u0000B\r\n"
    previous_ingress = ActionMailbox.ingress
    ActionMailbox.ingress = :postmark
    previous_password = ENV["RAILS_INBOUND_EMAIL_PASSWORD"]
    ENV["RAILS_INBOUND_EMAIL_PASSWORD"] = "secret"

    post "/rails/action_mailbox/postmark/inbound_emails", params: { RawEmail: raw },
      headers: { "Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials("actionmailbox", "secret") }

    assert_response :no_content
    assert_equal raw.b, ActionMailbox::InboundEmail.last.raw_email.download.b
  ensure
    ActionMailbox.ingress = previous_ingress
    ENV["RAILS_INBOUND_EMAIL_PASSWORD"] = previous_password
  end

  # --- search params ------------------------------------------------------

  test "an id filter that is no id lists nothing" do
    Event.create!(name: "Build night", start_time: 1.day.from_now, end_time: 1.day.from_now + 2.hours,
      event_type: event_types(:one), team: @robotics)
    sign_in @admin_user

    get "/events?q[team_id_eq]=bogus"

    assert_response :success
    assert_not_includes response.body, "Build night"
  end

  test "an id filter past the integer range lists nothing" do
    sign_in @admin_user

    get "/people?q[id_eq]=99999999999999999999"

    assert_response :success
    assert_not_includes response.body, "Student"
  end

  test "an id filter that is a number, not a uuid, excludes nothing" do
    sign_in @admin_user

    get "/people?q[id_not_eq]=123"

    assert_response :success
    assert_includes response.body, "Student"
  end

  test "an id list keeps its readable ids and matches nothing for the rest" do
    build_night, play_rehearsal = team_events
    sign_in @admin_user

    get "/events", params: { q: { team_id_in: [ build_night.team_id, "bogus" ] } }

    assert_response :success
    assert_includes response.body, build_night.name
    assert_not_includes response.body, play_rehearsal.name
  end

  test "an id exclusion list keeps its readable ids and drops the rest" do
    build_night, play_rehearsal = team_events
    sign_in @admin_user

    get "/events", params: { q: { team_id_not_in: [ build_night.team_id, "bogus" ] } }

    assert_response :success
    assert_not_includes response.body, build_night.name
    assert_includes response.body, play_rehearsal.name
  end

  test "an id filter that excludes no id is dropped" do
    sign_in @admin_user

    get "/people?q[id_not_eq]=bogus"

    assert_response :success
    assert_includes response.body, "Student"
  end

  test "malformed groupings and sorts are dropped" do
    sign_in @admin_user

    [ "/shortcuts?q[g]=x", "/shortcuts?q[s][a]=b", "/announcements?q[g]=x", "/shortcuts?q[c]=x" ].each do |path|
      get path
      assert_response :success, "#{path} was not listed"
    end
  end

  test "malformed groupings and sorts on a team's people list are dropped" do
    sign_in @admin_user

    get team_memberships_path(@robotics), params: { people_q: { g: "x", s: { a: "b" } } }

    assert_response :success
    assert_includes response.body, "Student"
  end

  test "a search box query that is no text is dropped" do
    sign_in @admin_user

    get "/search?q[a]=b"

    assert_response :success
  end

  test "a search Ransack still can't read goes back to the list without it" do
    sign_in @admin_user

    get "/shortcuts?page=2&q[g][0][g]=x"

    assert_redirected_to "/shortcuts?page=2"
    assert_equal "That search couldn't be read.", flash[:alert]
  end

  test "a search Ransack can't read on a doubled-slash path goes back to the list on this site" do
    sign_in @admin_user

    get "http://localhost//shortcuts?page=2&q[g][0][g]=x"

    assert_redirected_to "/shortcuts?page=2"
    assert_equal "/shortcuts?page=2", response.location.delete_prefix("http://localhost")
  end

  test "a list search sent as text or a list is no server error" do
    period = TimeClockPeriod.create!(name: "Fall", start_time: 1.month.ago, end_time: 1.month.from_now, team: @robotics)
    sign_in @admin_user

    [ "/questions?q=bogus", "/questions?q[]=a", "/shortcuts?q=bogus", "/shortcuts?q[]=a", "/time_clock_punches?q=bogus",
      "/time_clock_periods/#{period.to_param}?q=bogus" ].each do |path|
      get path
      assert_response :success, "#{path} was not listed"
    end
  end

  # Reads q as typed text, as the fork's item searches do.
  class TextQueryController < InternalController
    def index
      skip_policy_scope
      render plain: params[:q].is_a?(String) ? "text:#{params[:q]}" : "search:#{params[:q].to_unsafe_h.to_json}"
    end
  end

  test "a list search sent as text reaches a controller that reads it as text" do
    sign_in @admin_user

    with_routing do |routes|
      routes.draw { get "/text_query" => "unreadable_input_test/text_query#index" }

      get "/text_query?q=bracket"
      assert_equal "text:bracket", response.body

      get "/text_query?q[]=a"
      assert_equal "search:{}", response.body
    end
  end

  test "a birthday calendar feed with a search that is text is no server error" do
    sign_in @admin_user

    get "/calendar/calendar.json", params: { birthdays: "1", start_time: "2026-01-01", end_time: "2026-12-31", q: "bogus" }

    assert_response :success
  end

  test "a search Ransack can't read in a JSON request is a 422" do
    sign_in @admin_user

    post "/calendar/calendar.json", params: calendar_feed_params

    assert_response :unprocessable_entity
  end

  test "a search Ransack can't read is a 422 for a client that prefers JSON" do
    sign_in @admin_user

    get "/calendar/calendar", params: calendar_feed_params, headers: { "Accept" => "application/json, text/html" }

    assert_response :unprocessable_entity
  end

  test "a normal search and sort still work" do
    Shortcut.create!(name: "Alpha", target: "https://example.com/alpha", team: @robotics, color: "#ffffff")
    Shortcut.create!(name: "Beta", target: "https://example.com/beta", team: @robotics, color: "#ffffff")
    Shortcut.create!(name: "Gamma", target: "https://example.com/gamma", team: @robotics, color: "#ffffff")
    sign_in @admin_user

    get "/shortcuts?q[name_cont]=a&q[s]=name+desc"

    assert_response :success
    body = response.body
    assert_operator body.index("Gamma"), :<, body.index("Beta")
    assert_operator body.index("Beta"), :<, body.index("Alpha")

    get "/shortcuts?q[name_cont]=Bet"
    assert_includes response.body, "Beta"
    assert_not_includes response.body, "Gamma"
  end

  private

  def normal_sign_in_refusal
    post user_session_path, params: { user: { email: "nobody@example.com", password: "wrong" } }
    response.status
  end

  def team_events
    drama = Team.create!(name: "Drama", team_type: team_types(:one))
    [ [ "Build night", @robotics ], [ "Play rehearsal", drama ] ].map do |name, team|
      Event.create!(name: name, start_time: 1.day.from_now, end_time: 1.day.from_now + 2.hours, event_type: event_types(:one), team: team)
    end
  end

  def calendar_feed_params
    { events: "1", start_time: 1.week.ago.iso8601, end_time: 1.week.from_now.iso8601, q: { g: { "0" => { g: "x" } } } }
  end

  def note_params(noteable_nid:)
    { name: "Practice cancelled", start_time: 2.days.from_now, end_time: 2.days.from_now + 1.hour, noteable_nid: noteable_nid }
  end
end
