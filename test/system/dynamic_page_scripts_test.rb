require "application_system_test_case"
require_relative "../support/settings_test_helper"

class DynamicPageScriptsTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers
  include SettingsTestHelper

  setup do
    @restore_settings = SettingsTestHelper.apply(csp_enforce: "true", pages_escape_output: "true", local_auth: "true", local_signup: "true")
    content = <<~ERB
      <p id="report">waiting</p>
      <script>
        window.reportRuns = (window.reportRuns || 0) + 1
        document.getElementById("report").textContent = "ran " + window.reportRuns
      </script>
    ERB
    @page = Page.create!(title: "Report", content: content, viewer: "user", editor: "admin", dynamic: true)
    # The browser's log lasts the whole run; start from an empty one.
    visit new_user_session_path
    policy_violations
  end

  teardown { @restore_settings&.call }

  test "a dynamic page's inline script runs with the policy enforced" do
    sign_in users(:one)
    visit page_path(@page)

    assert_selector "#report", text: "ran 1"
    assert_empty policy_violations
  end

  test "a dynamic page's inline script runs after a Turbo visit" do
    sign_in users(:one)
    visit person_path(people(:one))
    turbo_visit page_path(@page)

    assert_report_ran_in_same_document
  end

  test "a dynamic page's inline script runs again when Turbo restores it" do
    sign_in users(:one)
    visit page_path(@page)
    assert_selector "#report", text: "ran 1"
    execute_script("window.sameDocument = true; Turbo.visit(arguments[0])", person_path(people(:one)))
    assert_current_path person_path(people(:one))

    go_back
    assert_selector "#report", text: "ran 2"
    go_forward
    assert_current_path person_path(people(:one))
    go_back

    assert_selector "#report", text: "ran 3"
    assert evaluate_script("window.sameDocument"), "Turbo loaded a new document"
    assert_empty policy_violations
  end

  test "a dynamic page's inline script runs after signing up through Turbo" do
    visit new_user_registration_path
    execute_script("window.sameDocument = true")
    fill_in "Email", with: "new-member@example.com"
    fill_in "Password", with: "correct-horse-1"
    fill_in "Password confirmation", with: "correct-horse-1"
    click_on "Sign up"
    assert_no_current_path new_user_registration_path

    turbo_visit page_path(@page)

    assert_report_ran_in_same_document
  end

  test "a dynamic page's inline script runs after resetting a password through Turbo" do
    token = users(:one).send(:set_reset_password_token)
    visit edit_user_password_path(reset_password_token: token)
    execute_script("window.sameDocument = true")
    fill_in "New password", with: "correct-horse-1"
    fill_in "Confirm new password", with: "correct-horse-1"
    click_on "Change my password"
    assert_no_current_path edit_user_password_path, ignore_query: true

    turbo_visit page_path(@page)

    assert_report_ran_in_same_document
  end

  # Signing out gives a new nonce, but Turbo keeps the signed-in document, and
  # signing up from the sign-in page through Turbo keeps it too. (The sign-in
  # form itself loads a new document.) The page's scripts are then blocked until
  # a reload.
  test "after signing out and up again through Turbo, a dynamic page's script runs once reloaded" do
    sign_in users(:one)
    visit person_path(people(:one))
    execute_script("window.sameDocument = true")

    click_on "Sign Out"
    assert_current_path new_user_session_path
    # The sign-in page still shows the sign-out flash. Which message depends
    # on what else is merged (Devise's own, or the sign-in requirement's).
    assert_selector ".alert", text: /Signed out successfully|You must be logged in to do that/
    assert evaluate_script("window.sameDocument"), "Turbo loaded a new document"

    click_on "Sign Up"
    # The sign-in page has an Email field too.
    assert_current_path new_user_registration_path
    assert_field "Password confirmation"
    fill_in "Email", with: "new-member@example.com"
    fill_in "Password", with: "correct-horse-1"
    fill_in "Password confirmation", with: "correct-horse-1"
    click_on "Sign up"
    assert_no_current_path new_user_registration_path
    turbo_visit page_path(@page)

    assert_selector "#report", text: "waiting"
    assert_not_empty policy_violations

    refresh
    assert_selector "#report", text: "ran 1"
    assert_empty policy_violations
  end

  test "a password reset request's notice shows on the sign-in page" do
    visit new_user_password_path
    fill_in "Email", with: users(:one).email
    click_on "Send me reset password instructions"

    assert_current_path new_user_session_path
    assert_text "you will receive a password recovery link"
  end

  private
    def turbo_visit(path)
      execute_script("window.sameDocument = window.sameDocument ?? true; Turbo.visit(arguments[0])", path)
      assert_current_path path
    end

    def assert_report_ran_in_same_document
      assert_selector "#report", text: "ran 1"
      assert evaluate_script("window.sameDocument"), "Turbo loaded a new document"
      assert_empty policy_violations
    end

    def policy_violations
      page.driver.browser.logs.get(:browser).map(&:message).grep(/Content Security Policy/i)
    end
end
