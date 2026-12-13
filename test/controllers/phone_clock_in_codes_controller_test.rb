require "test_helper"
require_relative "../support/settings_test_helper"

class PhoneClockInCodesControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include SettingsTestHelper

  setup do
    host! "localhost"
    PhoneClockInCodesController::TEST_STORE.clear
    @restore_settings = SettingsTestHelper.apply(feature_phone_clock_in: "true")
    @user = User.create!(email: "member@example.com", password: "Password1!")
    @person = Person.create!(user: @user, first_name: "Pat", last_name: "Phone")
  end

  teardown do
    @restore_settings&.call
  end

  test "the page itself makes no code" do
    sign_in @user

    assert_no_difference -> { PhoneClockInCode.count } do
      get phone_clock_in_code_path
    end
    assert_response :success
    assert_select "[data-controller=phone-clock-in]"
  end

  test "a code is made for the signed-in person, whoever the request names" do
    other = Person.create!(first_name: "Olly", last_name: "Other")
    sign_in @user

    post phone_clock_in_code_path, params: { person_id: other.id }

    assert_response :success
    assert_select "svg.phone-clock-in-qr"
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_equal @person, PhoneClockInCode.sole.person
  end

  test "someone signed out gets no code" do
    post phone_clock_in_code_path

    assert_redirected_to new_user_session_path
    assert_equal 0, PhoneClockInCode.count
  end

  test "a kiosk account gets no code" do
    @user.update!(kiosk: true)
    sign_in @user

    post phone_clock_in_code_path

    assert_redirected_to time_kiosk_path
    assert_equal 0, PhoneClockInCode.count
  end

  test "an admin viewing the site as someone else doesn't get their code" do
    admin = User.create!(email: "admin@example.com", password: "Password1!", admin: true)
    Person.create!(user: admin, first_name: "Ada", last_name: "Admin")
    sign_in admin
    post impersonate_person_path(@person)

    get phone_clock_in_code_path
    assert_redirected_to root_path
    post phone_clock_in_code_path
    assert_redirected_to root_path
    assert_equal 0, PhoneClockInCode.count
  end

  test "turned off, there is no page and no code" do
    sign_in @user

    with_settings(feature_phone_clock_in: "false") do
      get phone_clock_in_code_path
      assert_redirected_to root_path
      post phone_clock_in_code_path
      assert_redirected_to root_path
    end
    assert_equal 0, PhoneClockInCode.count
  end

  test "asking for codes too fast is refused" do
    sign_in @user
    30.times { post phone_clock_in_code_path }
    assert_response :success

    post phone_clock_in_code_path
    assert_response :too_many_requests
  end
end
