require "test_helper"

class UsersControllerEscalationTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    host! "localhost"

    @user = User.create!(email: "student@example.com", password: "Password1!")
    @person = Person.create!(user: @user, first_name: "Sam", last_name: "Student")
  end

  teardown do
    AuthenticationRateLimits.store = nil
  end

  test "a member can't give their own login admin, architect or kiosk" do
    assert_not @user.admin?
    assert_not @user.architect?
    assert_not @user.kiosk?
    sign_in @user

    # A real email change goes along, to show the rest of the update is saved.
    patch person_user_path(@person), params: { user: {
      email: "sam@example.com", old_password: "Password1!",
      admin: "1", architect: "1", kiosk: "1"
    } }

    assert_redirected_to person_path(@person)
    @user.reload
    assert_equal "sam@example.com", @user.email
    assert_not @user.admin?, "a member made themselves an admin"
    assert_not @user.architect?, "a member made themselves an architect"
    assert_not @user.kiosk?, "a member made their login a kiosk"
  end

  test "a member can't set those flags through account registration either" do
    sign_in @user

    patch user_registration_path, params: { user: {
      email: "sam@example.com", current_password: "Password1!",
      admin: "1", architect: "1", kiosk: "1"
    } }

    @user.reload
    assert_equal "sam@example.com", @user.email
    assert_not @user.admin?, "a member made themselves an admin"
    assert_not @user.architect?, "a member made themselves an architect"
    assert_not @user.kiosk?, "a member made their login a kiosk"
  end
end
