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

  private

  def scan(value)
    find_field("Token").send_keys(value, :enter)
  end

  def create_person(email)
    user = User.create!(email: email, password: "Password1!")
    Person.create!(user: user, first_name: email[/\A\w+/].capitalize, last_name: "Person")
  end
end
