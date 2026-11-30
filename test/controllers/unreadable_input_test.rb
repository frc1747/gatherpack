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

  # --- NUL bytes ----------------------------------------------------------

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

  # --- search params ------------------------------------------------------

  test "an id filter that is no id lists nothing" do
    Event.create!(name: "Build night", start_time: 1.day.from_now, end_time: 1.day.from_now + 2.hours,
      event_type: event_types(:one), team: @robotics)
    sign_in @admin_user

    get "/events?q[team_id_eq]=bogus"

    assert_response :success
    assert_not_includes response.body, "Build night"
  end

  test "an id filter past the integer range is ignored" do
    sign_in @admin_user

    get "/people?q[id_eq]=99999999999999999999"

    assert_response :success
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

  test "a search Ransack still can't read goes back to the list without it" do
    sign_in @admin_user

    get "/shortcuts?page=2&q[g][0][g]=x"

    assert_redirected_to "/shortcuts?page=2"
    assert_equal "That search couldn't be read.", flash[:alert]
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

  def note_params(noteable_nid:)
    { name: "Practice cancelled", start_time: 2.days.from_now, end_time: 2.days.from_now + 1.hour, noteable_nid: noteable_nid }
  end
end
