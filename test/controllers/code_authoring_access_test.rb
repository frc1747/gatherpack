require "test_helper"

# Hooks and reports run their stored code, so only architects may write them.
class CodeAuthoringAccessTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    host! "localhost"

    @admin = create_user("admin@example.com", admin: true)
    @architect = create_user("architect@example.com", admin: true, architect: true)
  end

  test "an admin who isn't an architect can't create a hook" do
    sign_in @admin

    assert_no_difference -> { Hook.count } do
      post hooks_path, params: { hook: hook_attributes }
    end
    assert_redirected_to root_path
  end

  test "an architect can create a hook" do
    sign_in @architect

    assert_difference -> { Hook.count }, 1 do
      post hooks_path, params: { hook: hook_attributes }
    end
  end

  test "an admin who isn't an architect can't create a report" do
    sign_in @admin

    assert_no_difference -> { Report.count } do
      post reports_path, params: { report: report_attributes }
    end
    assert_redirected_to root_path
  end

  test "an architect can create a report" do
    sign_in @architect

    assert_difference -> { Report.count }, 1 do
      post reports_path, params: { report: report_attributes }
    end
  end

  private

  def hook_attributes
    { name: "Sync", event: "people - update", code: "Rails.logger.info('sync')" }
  end

  def report_attributes
    { name: "Roster", code: "Person.count" }
  end

  def create_user(email, **flags)
    user = User.create!(email: email, password: "Password1!", **flags)
    Person.create!(user: user, first_name: "Test", last_name: "Person")
    user
  end
end
