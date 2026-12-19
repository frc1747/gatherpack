require "test_helper"
require_relative "../support/settings_test_helper"

class TimeKioskPhoneCodeTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include SettingsTestHelper

  setup do
    host! "localhost"
    TimeKioskController::TEST_STORE.clear
    @restore_settings = SettingsTestHelper.apply(feature_phone_clock_in: "true")

    @team = Team.create!(name: "Robotics", team_type: team_types(:one))
    @period = TimeClockPeriod.create!(name: "Build Season", team: @team, start_time: Date.yesterday, end_time: Date.tomorrow, permission: :added_by_user)
    @member = create_person("member@example.com")
    Membership.create!(person: @member, team: @team)
    @card = Token.create!(value: "174712345678", tokenable: @member)

    kiosk_user = create_person("kiosk@example.com").user
    kiosk_user.update!(kiosk: true)
    sign_in kiosk_user
  end

  teardown do
    @restore_settings&.call
    FileUtils.rm_f(store.path)
  end

  test "a phone code clocks the person in like their card, once" do
    kiosk_setting(:time_kiosk_allow_unassigned, "false")
    code = PhoneClockInCode.issue!(@member)

    assert_difference -> { @member.time_clock_punches.count } do
      scan code
    end
    assert_select "h3", text: @member.identifier_name

    scan code
    assert_select ".alert-warning", text: /already used or has run out/
    assert_select "h3", text: @member.identifier_name, count: 0
  end

  test "a code over GET is refused and not used up" do
    code = PhoneClockInCode.issue!(@member)

    get time_kiosk_path, params: { time_kiosk: { tool: "find_token", token_value: code } }
    assert_select "h3", text: @member.identifier_name, count: 0

    scan code
    assert_select "h3", text: @member.identifier_name
  end

  test "turned off, a phone code isn't recognized" do
    code = PhoneClockInCode.issue!(@member)

    with_settings(feature_phone_clock_in: "false") { scan code }

    assert_select ".alert-warning", text: /Card not recognized/
  end

  test "cards keep working" do
    scan @card.value

    assert_select "h3", text: @member.identifier_name
  end

  test "members of the phone-only team and teams under it can't use a card" do
    parent = Team.create!(name: "Everyone", team_type: team_types(:one))
    @team.update!(parent: parent)
    kiosk_setting(:time_kiosk_phone_only_team, parent.id)

    assert_no_difference -> { TimeClockPunch.count } do
      scan @card.value
    end
    assert_select ".alert-warning", text: /Use the clock-in code on your phone/

    scan PhoneClockInCode.issue!(@member)
    assert_select "h3", text: @member.identifier_name
  end

  test "someone in the phone-only team with no login keeps using their card" do
    kiosk_setting(:time_kiosk_phone_only_team, @team.id)
    no_login = Person.create!(first_name: "Nat", last_name: "Nologin")
    Membership.create!(person: no_login, team: @team)
    Token.create!(value: "174700000002", tokenable: no_login)

    scan "174700000002"

    assert_select "h3", text: no_login.identifier_name
  end

  test "with managers needing a phone code, a card can't clock others out, even by hand" do
    manager = create_manager
    punch = TimeClockPunch.create!(person: @member, time_clock_period: @period, start_time: 1.hour.ago, created_by: "kiosk")
    kiosk_setting(:time_kiosk_managers_need_phone_code, "true")

    scan "174700000001"
    assert_select "#managerModal a", text: /Clock Out/, count: 0
    assert_select "a", text: "Manager", count: 0

    card_ref = manager.signed_id(purpose: TimeKiosk::PERSON_REF_PURPOSE, expires_in: 5.minutes)
    post time_kiosk_path, params: { time_kiosk: { tool: "punch_out_all", person_ref: card_ref } }
    post time_kiosk_path, params: { time_kiosk: { tool: "punch_out_period", time_clock_period_id: @period.id, person_ref: card_ref } }
    assert_nil punch.reload.end_time
  end

  test "with managers needing a phone code, the Manager window works after a phone scan" do
    manager = create_manager
    punch = TimeClockPunch.create!(person: @member, time_clock_period: @period, start_time: 1.hour.ago, created_by: "kiosk")
    kiosk_setting(:time_kiosk_managers_need_phone_code, "true")

    scan PhoneClockInCode.issue!(manager)
    link = css_select("#managerModal a[href*=punch_out_period]").first
    post link["href"]

    assert punch.reload.end_time
  end

  private

  def scan(value)
    post time_kiosk_path, params: { time_kiosk: { tool: "find_token", token_value: value } }
    assert_response :success
  end

  def create_person(email)
    user = User.create!(email: email, password: "Password1!")
    Person.create!(user: user, first_name: email[/\A\w+/].capitalize, last_name: "Person")
  end

  def create_manager
    create_person("manager@example.com").tap do |manager|
      Membership.create!(person: manager, team: @team, manager: true)
      Token.create!(value: "174700000001", tokenable: manager)
    end
  end

  def kiosk_setting(key, value)
    store.transaction { store[key] = value }
  end

  # The kiosk reads its settings from its own file (TimeKiosk::Config).
  def store
    TimeKiosk::Config.send(:store)
  end
end
