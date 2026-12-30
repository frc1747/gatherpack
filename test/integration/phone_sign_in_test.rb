require "test_helper"
require_relative "../support/settings_test_helper"

class PhoneSignInTest < ActionDispatch::IntegrationTest
  PASSWORD = "Password1!"
  IPHONE = "Mozilla/5.0 (iPhone; CPU iPhone OS 19_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/19.0 Mobile/15E148 Safari/604.1"
  ANDROID = "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Mobile Safari/537.36"
  ANDROID_TABLET = "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36"
  COMPUTER = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36"

  setup do
    host! "localhost"
    @restore_settings = SettingsTestHelper.apply(phone_sign_in_days: "30")
    @user = User.create!(email: "member@example.com", password: PASSWORD)
    @person = Person.create!(user: @user, first_name: "Pat", last_name: "Phone")
  end

  teardown do
    @restore_settings&.call
  end

  test "a phone stays signed in past the idle timeout" do
    [ IPHONE, ANDROID ].each do |agent|
      phone = device(agent)
      travel(Devise.timeout_in * 5) { assert_signed_in phone }
    end
  end

  test "a phone is signed back in after its browser closes" do
    phone = device(IPHONE)
    close_browser(phone)

    assert_signed_in phone
  end

  test "computers and tablets still time out" do
    [ COMPUTER, ANDROID_TABLET ].each do |agent|
      other = device(agent)
      travel(Devise.timeout_in * 2) { refute_signed_in other }
    end
    assert_equal 0, PhoneSignIn.count
  end

  test "using the phone starts the days again; leaving it unused ends them" do
    phone = device(IPHONE)

    travel(20.days) { assert_signed_in phone }
    travel 40.days do
      close_browser(phone)
      assert_signed_in phone
    end
    travel(71.days) { refute_signed_in phone }
  end

  test "signing out on the phone ends it, and a copied cookie with it" do
    phone = device(IPHONE)
    copied = phone.cookies["phone_sign_in"]
    assert copied.present?, "precondition: the phone has its cookie"

    phone.delete destroy_user_session_path
    refute_signed_in phone

    phone.cookies["phone_sign_in"] = copied
    refute_signed_in phone
  end

  test "signing out on the phone works after its session was ended elsewhere" do
    phone = device(IPHONE)
    device(COMPUTER).delete destroy_user_session_path

    phone.delete destroy_user_session_path

    assert_equal 0, PhoneSignIn.count
    refute_signed_in phone
  end

  test "a short setting still counts from the last use" do
    Settings[:phone_sign_in_days] = "1"
    phone = device(IPHONE)

    travel(20.hours) { assert_signed_in phone }
    travel(40.hours) { assert_signed_in phone }
    travel(66.hours) { refute_signed_in phone }
  end

  test "a phone still signed in isn't shown the sign-in or password forms" do
    phone = device(IPHONE)

    [ new_user_session_path, new_user_password_path ].each do |path|
      close_browser(phone)
      phone.get path, headers: { "User-Agent" => IPHONE }
      phone.assert_redirected_to root_path
    end
  end

  test "signing out on a computer leaves the phone signed in" do
    phone = device(IPHONE)
    computer = device(COMPUTER)

    computer.delete destroy_user_session_path

    refute_signed_in computer
    assert_signed_in phone
  end

  test "changing the password signs phones out" do
    phone = device(IPHONE)

    @user.update!(password: "NewPass123!", password_confirmation: "NewPass123!")

    refute_signed_in phone
    assert_equal 0, PhoneSignIn.count
  end

  test "a login that becomes a kiosk account isn't kept signed in" do
    phone = device(IPHONE)
    @user.update!(kiosk: true)
    close_browser(phone)

    refute_signed_in phone
  end

  test "a remember-me cookie copied to a phone doesn't start a phone sign-in" do
    computer = device(COMPUTER, remember_me: "1")
    thief = open_session
    thief.host! "localhost"
    thief.cookies["remember_user_token"] = computer.cookies["remember_user_token"]

    thief.get person_path(@person), headers: { "User-Agent" => IPHONE }

    thief.assert_response :success
    assert_equal 0, PhoneSignIn.count
  end

  test "only a digest of the phone's secret is stored" do
    device(IPHONE)

    assert_match(/\A\h{64}\z/, PhoneSignIn.sole.digest)
  end

  test "at 0 days phones time out like anything else, including ones already kept" do
    phone = device(IPHONE)

    with_settings(phone_sign_in_days: "0") do
      travel(Devise.timeout_in * 2) { refute_signed_in phone }
      device(IPHONE)
    end
    assert_operator PhoneSignIn.count, :<=, 1
  end

  private

  include SettingsTestHelper

  # A browser that has just signed in by password.
  def device(agent, remember_me: "0")
    open_session.tap do |session|
      session.host! "localhost"
      session.define_singleton_method(:agent) { agent }
      session.post user_session_path, params: { user: { email: @user.email, password: PASSWORD, remember_me: remember_me } }, headers: { "User-Agent" => agent }
      session.assert_redirected_to root_path
    end
  end

  def close_browser(session)
    session.cookies.delete(Rails.application.config.session_options[:key])
  end

  def assert_signed_in(session)
    session.get person_path(@person), headers: { "User-Agent" => session.agent }
    session.assert_response :success
  end

  def refute_signed_in(session)
    session.get person_path(@person), headers: { "User-Agent" => session.agent }
    session.assert_response :redirect
  end
end
