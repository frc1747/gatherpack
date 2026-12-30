require "application_system_test_case"
require_relative "../support/settings_test_helper"

class PhoneClockInTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers

  setup do
    TimeKioskController::TEST_STORE.clear
    PhoneClockInCodesController::TEST_STORE.clear
    @restore_settings = SettingsTestHelper.apply(feature_phone_clock_in: "true")
    @member = create_person("member@example.com")
  end

  teardown do
    @restore_settings&.call
  end

  test "the phone shows a code, and takes it down when a new one can't be had" do
    sign_in @member.user
    visit phone_clock_in_code_path

    assert_selector "svg.phone-clock-in-qr"
    assert_selector "[data-phone-clock-in-target=status]", exact_text: "", visible: :all

    @restore_settings.call
    @restore_settings = SettingsTestHelper.apply(feature_phone_clock_in: "false")
    page.execute_script <<~JS
      const element = document.querySelector("[data-controller=phone-clock-in]")
      window.Stimulus.getControllerForElementAndIdentifier(element, "phone-clock-in").refresh()
    JS

    assert_text "Couldn't get a code"
    assert_no_selector "svg.phone-clock-in-qr"
    assert_no_selector ".phone-clock-in-countdown"
    assert_button "Show code"
  end

  test "a page left open stops showing codes until asked" do
    sign_in @member.user
    visit phone_clock_in_code_path
    assert_selector "svg.phone-clock-in-qr"

    page.execute_script <<~JS
      const element = document.querySelector("[data-controller=phone-clock-in]")
      const controller = window.Stimulus.getControllerForElementAndIdentifier(element, "phone-clock-in")
      controller.shownAt -= controller.showForValue
      controller.refresh()
    JS
    assert_no_selector "svg.phone-clock-in-qr"

    click_button "Show code"
    assert_selector "svg.phone-clock-in-qr"
  end

  test "a scanner reading the same phone twice doesn't replace the person's screen" do
    kiosk_user = create_person("kiosk@example.com").user
    kiosk_user.update!(kiosk: true)
    sign_in kiosk_user
    code = PhoneClockInCode.issue!(@member)

    visit time_kiosk_path
    scan code
    assert_selector "h3", text: @member.identifier_name

    scan code
    assert_field "Token", with: ""
    assert_selector "h3", text: @member.identifier_name
    assert_no_text "already used"
  end

  test "once the kiosk scans the code, the phone shows a check in its place" do
    sign_in @member.user
    visit phone_clock_in_code_path
    assert_selector "svg.phone-clock-in-qr"
    assert_no_selector ".phone-clock-in-scanned"
    seconds = find(".phone-clock-in-countdown", text: /\A\d+s\z/).text.to_i
    assert_includes 1..30, seconds
    assert_no_selector ".phone-clock-in-countdown", exact_text: "#{seconds}s", wait: 5

    # What a scan at the kiosk does to the code.
    assert_equal 1, PhoneClockInCode.where(person: @member).delete_all

    assert_text "Scanned"
    assert_selector ".phone-clock-in-scanned"
    assert_no_selector "svg.phone-clock-in-qr"
    assert_no_selector ".phone-clock-in-countdown"
    assert_no_button "Show code"

    # Coming back to the page later, to clock out.
    page.execute_script("document.dispatchEvent(new Event('visibilitychange'))")
    assert_selector "svg.phone-clock-in-qr"
    assert_no_selector ".phone-clock-in-scanned"
    assert_selector ".phone-clock-in-countdown"
  end

  test "a card left at the scanner is read once, and again after it has been away" do
    kiosk_user = create_person("kiosk@example.com").user
    kiosk_user.update!(kiosk: true)
    Token.create!(value: "174712345678", tokenable: @member)
    sign_in kiosk_user
    visit time_kiosk_path
    page.execute_script("window.scans = 0; document.addEventListener('turbo:submit-end', () => window.scans++)")

    scan "174712345678"
    assert_selector "h3", text: @member.identifier_name
    assert_equal 1, page.evaluate_script("window.scans")

    # Rereads for longer than the gap itself: each one puts the end off.
    page.execute_script("window.realNow = Date.now; window.ahead = 0; Date.now = () => window.realNow.call(Date) + window.ahead")
    3.times do
      page.execute_script("window.ahead += 3000")
      scan "174712345678"
      assert_field "Token", with: ""
    end
    assert_equal 1, page.evaluate_script("window.scans")

    page.execute_script("window.ahead += 6000")
    scan "174712345678"
    assert_field "Token", with: ""
    page.document.synchronize { raise Capybara::ElementNotFound unless page.evaluate_script("window.scans") == 2 }
  end

  private

  def scan(value)
    find_field("Token").send_keys(value, :enter)
  end

  def create_person(email)
    user = User.create!(email: email, password: "Password1!")
    Person.create!(user: user, first_name: email[/\A\w+/].capitalize, last_name: "Person")
  end
end
