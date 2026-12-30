require "test_helper"
require_relative "../support/settings_test_helper"

class CspEnforceSettingsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include SettingsTestHelper

  setup do
    host! "localhost"
    user = User.create!(email: "admin@example.com", password: "Password1!", admin: true)
    Person.create!(user: user, first_name: "Test", last_name: "Admin")
    sign_in user
  end

  test "the settings page shows the setting and saves it" do
    with_settings(csp_enforce: "false") do
      get settings_path

      assert_response :success
      assert_select "select[name='settings[csp_enforce]'] option[selected][value=false]"
      assert_includes response.body, "Enforce content security policy"

      post update_settings_path, params: { settings: { csp_enforce: "true" } }

      assert_redirected_to settings_path
      assert Settings[:csp_enforce]

      get settings_path
      assert_select "select[name='settings[csp_enforce]'] option[selected][value=true]"
      assert response.headers["Content-Security-Policy"].present?
    end
  end
end
