require "test_helper"

# Malformed or tampered input on these screens gets a refusal or a sensible
# default, never a server error.
class MalformedInputTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    host! "localhost"

    @team = Team.create!(name: "Den A", team_type: team_types(:one), join_permission: "has_account")
    @admin = create_member("admin@example.com", "Ada", "Admin", admin: true)
    @member = create_member("member@example.com", "Max", "Member")
    @teammate = create_member("teammate@example.com", "Tess", "Teammate")
  end

  # --- calendar feed --------------------------------------------------------

  test "the calendar feed refuses a malformed start time" do
    sign_in @admin.user

    post "/calendar/calendar.json", params: { events: "1", start_time: "2026-11-01T00:00:00.000ZNULL", end_time: "2026-12-01T00:00:00.000Z" }, as: :json

    assert_response :bad_request
    assert_equal [], response.parsed_body
  end

  test "the calendar feed refuses a malformed start time when showing birthdays" do
    sign_in @admin.user

    post "/calendar/calendar.json", params: { birthdays: "1", start_time: "2026-11-01T00:00:00.000ZNULL", end_time: "2026-12-01T00:00:00.000Z", q: { name_i_cont: "" } }, as: :json

    assert_response :bad_request
    assert_equal [], response.parsed_body
  end

  test "the calendar feed refuses a missing end time" do
    sign_in @admin.user

    post "/calendar/calendar.json", params: { events: "1", notes: "1", start_time: "2026-11-01T00:00:00.000Z" }, as: :json

    assert_response :bad_request
    assert_equal [], response.parsed_body
  end

  test "the calendar feed still answers a valid range" do
    event = Event.create!(name: "Den meeting", team: @team, event_type: event_types(:one), start_time: Time.zone.parse("2026-11-10 18:00"), end_time: Time.zone.parse("2026-11-10 19:00"))
    sign_in @admin.user

    post "/calendar/calendar.json", params: { events: "1", birthdays: "1", start_time: "2026-11-01T00:00:00.000Z", end_time: "2026-12-01T00:00:00.000Z", q: { name_i_cont: "" } }, as: :json

    assert_response :success
    assert_includes response.parsed_body.map { |entry| entry["id"] }, event.id
  end

  test "the calendar feed refuses a year it can't store" do
    sign_in @admin.user

    [ %w[ 1899-12-01T00:00:00Z 1899-12-31T00:00:00Z ], %w[ 2201-01-01T00:00:00Z 2201-01-31T00:00:00Z ] ].each do |start_time, end_time|
      post "/calendar/calendar.json", params: { events: "1", start_time: start_time, end_time: end_time }, as: :json

      assert_response :bad_request
      assert_equal [], response.parsed_body
    end
  end

  test "the calendar feed answers a range longer than a year" do
    event = Event.create!(name: "Den meeting", team: @team, event_type: event_types(:one), start_time: Time.zone.parse("2027-11-10 18:00"), end_time: Time.zone.parse("2027-11-10 19:00"))
    sign_in @admin.user

    post "/calendar/calendar.json", params: { events: "1", birthdays: "1", start_time: "2026-01-01T00:00:00Z", end_time: "2027-12-31T00:00:00Z", q: { name_i_cont: "" } }, as: :json

    assert_response :success
    assert_includes response.parsed_body.map { |entry| entry["id"] }, event.id
  end

  test "the calendar feed refuses a team or person given as a list or hash" do
    sign_in @admin.user
    range = { start_time: "2026-01-01T00:00:00Z", end_time: "2026-12-31T00:00:00Z" }

    [
      { birthdays: "1", q: { name_i_cont: "", team_id_eq: [ @team.id ] } },
      { events: "1", person_id: [ @member.id ] },
      { notes: "1", person_id: { id: @member.id } }
    ].each do |query|
      post "/calendar/calendar.json", params: range.merge(query), as: :json

      assert_response :bad_request, "for #{query.inspect}"
      assert_equal [], response.parsed_body
    end

    # A team id sent as a hash is turned into an id that matches nothing
    # before the action runs, so it's an unknown team, as for any other.
    post "/calendar/calendar.json", params: range.merge(birthdays: "1", q: { name_i_cont: "", team_id_eq: { id: @team.id } }), as: :json
    assert_response :not_found
  end

  test "the birthday feed answers with no search or a plain-text one" do
    sign_in @admin.user

    [ {}, { q: "x" } ].each do |query|
      post "/calendar/calendar.json", params: { birthdays: "1", start_time: "2026-01-01T00:00:00Z", end_time: "2026-12-31T00:00:00Z" }.merge(query), as: :json

      assert_response :success
    end
  end

  # --- relationships --------------------------------------------------------

  test "the new relationship form opens with no type chosen" do
    sign_in @member.user

    get new_person_relationship_path(@member)

    assert_response :success
  end

  test "adding a relationship with no type shows the form again" do
    sign_in @member.user

    assert_no_difference -> { Relationship.count } do
      post person_relationships_path(@member), params: { relationship: { child_id: @teammate.id } }
    end

    assert_response :unprocessable_entity
    assert_select "form"
    assert_match "Choose who this person is in the relationship", response.body
  end

  test "adding a relationship with an unknown side shows the form again" do
    sign_in @member.user

    assert_no_difference -> { Relationship.count } do
      post person_relationships_path(@member), params: { relationship: { start_node: "#{relationship_types(:one).id}:x", child_id: @teammate.id } }
    end

    assert_response :unprocessable_entity
    assert_select "form"
  end

  test "adding a relationship with both people but no type creates nothing" do
    sign_in @member.user

    assert_no_difference -> { Relationship.count } do
      post person_relationships_path(@member), params: { relationship: { parent_id: @member.id, child_id: @teammate.id } }
    end

    assert_response :unprocessable_entity
    assert_match "Choose who this person is in the relationship", response.body
  end

  test "adding a relationship with a type id but no start node is refused" do
    open_type = RelationshipType.create!(parent_label: "Mentor", child_label: "Mentee", permission: "added_by_user")
    sign_in @member.user

    assert_no_difference -> { Relationship.count } do
      post person_relationships_path(@member), params: { relationship: { relationship_type_id: open_type.id, parent_id: @member.id, child_id: @teammate.id } }
    end

    assert_response :unprocessable_entity
    assert_match "Choose who this person is in the relationship", response.body
  end

  test "adding a relationship of an unknown type shows the form again" do
    sign_in @member.user

    assert_no_difference -> { Relationship.count } do
      post person_relationships_path(@member), params: { relationship: { start_node: "bogus:p", child_id: @teammate.id } }
    end

    assert_response :unprocessable_entity
    assert_match "Choose who this person is in the relationship", response.body
  end

  test "a relationship with no type or person adds an error instead of raising" do
    relationship = Relationship.new

    relationship.reify

    assert_includes relationship.errors[:start_node], "Choose who this person is in the relationship"
  end

  # --- teams ----------------------------------------------------------------

  test "the team list ignores a value given to the top-level filter" do
    sign_in @admin.user

    [ "1", "ZAP", [ "1", "2" ] ].each do |value|
      get teams_path, params: { q: { top_level: value } }

      assert_response :success
    end
  end

  test "updating a team with an unknown join permission is refused" do
    sign_in @admin.user

    patch team_path(@team), params: { team: { join_permission: "x" } }

    assert_response :unprocessable_entity
    assert_select ".invalid-feedback, .error", text: /is not included in the list/
    assert_equal "has_account", @team.reload.join_permission
  end

  test "updating a team with an out-of-range or numeric join permission is refused" do
    sign_in @admin.user

    [ "2147483648", "1" ].each do |value|
      patch team_path(@team), params: { team: { join_permission: value } }

      assert_response :unprocessable_entity
      assert_equal "has_account", @team.reload.join_permission
    end
  end

  test "updating a team with a real join permission still works" do
    sign_in @admin.user

    patch team_path(@team), params: { team: { join_permission: "requires_approval" } }

    assert_redirected_to team_path(@team)
    assert_equal "requires_approval", @team.reload.join_permission
  end

  # --- time clock summary ---------------------------------------------------

  test "the time clock summary falls back to the period's dates for junk times" do
    period = TimeClockPeriod.create!(name: "Build season", team: @team, permission: "added_by_admin",
                                     start_time: Time.zone.parse("2026-01-05 09:00"), end_time: Time.zone.parse("2026-01-20 17:00"))
    sign_in @admin.user

    [ { starts_at: "junk", ends_at: "junk" }, { starts_at: "2026-13-45T99:99", ends_at: "2026-01-20T25:00:00" } ].each do |range|
      get summary_time_clock_period_path(period), params: range

      assert_response :success
      assert_select "input[name=starts_at][value=?]", "2026-01-05T00:00"
      assert_select "input[name=ends_at][value=?]", "2026-01-20T00:00"
    end
  end

  test "the time clock summary falls back to the period's dates for a year it can't store" do
    period = TimeClockPeriod.create!(name: "Build season", team: @team, permission: "added_by_admin",
                                     start_time: Time.zone.parse("2026-01-05 09:00"), end_time: Time.zone.parse("2026-01-20 17:00"))
    sign_in @admin.user

    [ { starts_at: "1899-12-01T00:00", ends_at: "1899-12-31T00:00" }, { starts_at: "2201-01-01T00:00", ends_at: "2201-01-31T00:00" } ].each do |range|
      get summary_time_clock_period_path(period), params: range

      assert_response :success
      assert_select "input[name=starts_at][value=?]", "2026-01-05T00:00"
      assert_select "input[name=ends_at][value=?]", "2026-01-20T00:00"
    end
  end

  test "the time clock summary falls back to the period's dates for a span longer than 400 days" do
    period = TimeClockPeriod.create!(name: "Build season", team: @team, permission: "added_by_admin",
                                     start_time: Time.zone.parse("2026-01-05 09:00"), end_time: Time.zone.parse("2026-01-20 17:00"))
    sign_in @admin.user

    get summary_time_clock_period_path(period), params: { starts_at: "2026-01-01T00:00", ends_at: "2027-02-06T00:00" }

    assert_response :success
    assert_select "input[name=starts_at][value=?]", "2026-01-05T00:00"
    assert_select "input[name=ends_at][value=?]", "2026-01-20T00:00"
  end

  test "the time clock summary still uses a valid range" do
    period = TimeClockPeriod.create!(name: "Build season", team: @team, permission: "added_by_admin",
                                     start_time: Time.zone.parse("2026-01-05 09:00"), end_time: Time.zone.parse("2026-01-20 17:00"))
    sign_in @admin.user

    get summary_time_clock_period_path(period), params: { starts_at: "2026-01-08T00:00", ends_at: "2026-01-12T00:00" }

    assert_response :success
    assert_select "input[name=starts_at][value=?]", "2026-01-08T00:00"
    assert_select "input[name=ends_at][value=?]", "2026-01-12T00:00"
  end

  test "a punch with an end time but no start time is invalid, not an error" do
    punch = TimeClockPunch.new(person: @member, end_time: Time.current)

    assert_not punch.valid?
    assert_includes punch.errors[:start_time], "can't be blank"
  end

  test "editing a punch with a blank or unreadable start time is refused" do
    punch = TimeClockPunch.create!(person: @member, start_time: Time.zone.parse("2026-01-06 15:00"), end_time: Time.zone.parse("2026-01-06 17:00"))
    sign_in @admin.user

    [ "", "junk" ].each do |value|
      patch time_clock_punch_path(punch), params: { time_clock_punch: { start_time: value } }

      assert_response :unprocessable_entity
      assert_equal Time.zone.parse("2026-01-06 15:00"), punch.reload.start_time
    end
  end

  test "a punch with no start time still names itself" do
    assert_match "Max Member", TimeClockPunch.new(person: @member).identifier_name
  end

  # --- logins ---------------------------------------------------------------

  test "a login update ignores a person id" do
    sign_in @admin.user
    login = @member.user

    patch person_user_path(@member), params: { user: { email: login.email, person_id: @teammate.id } }

    assert_redirected_to person_path(@member)
    assert_equal login, @member.reload.user
    assert_equal "teammate@example.com", @teammate.reload.user.email
  end

  private

  def create_member(email, first, last, admin: false)
    user = User.create!(email: email, password: "Password1!", admin: admin)
    person = Person.create!(user: user, first_name: first, last_name: last)
    Membership.create!(person: person, team: @team)
    person
  end
end
