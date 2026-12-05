require "test_helper"
require_relative "../support/forms_world"
require_relative "../support/settings_test_helper"

class FormPolicyTest < ActiveSupport::TestCase
  include FormsWorld
  include SettingsTestHelper

  setup do
    build_person_fields_world
    BadgeAssignment.create!(badge: create_world_badge("Student Leader"), person: person(:a1))
  end

  test "a form creator creates forms for their own teams, with or without an event" do
    with_settings(feature_forms: "true", forms_creator_badge: "student leader") do
      event = Event.create!(name: "Den A Night", event_type: event_types(:one), team: @den_a, start_time: 2.days.from_now)
      user = person(:a1).user
      assert FormPolicy.new(user, Form.new(team: @den_a)).create?
      assert FormPolicy.new(user, Form.new(team: @den_a, event: event)).create?
      assert_not FormPolicy.new(user, Form.new(team: @den_b)).create?
      assert_not FormPolicy.new(person(:a2).user, Form.new(team: @den_a)).create?, "without the badge"
    end
  end

  test "any signed-in member may open a form's link; only some see its results" do
    form = create_world_form
    assert FormPolicy.new(person(:outsider).user, form).link?
    assert_not FormPolicy.new(person(:outsider).user, form).show?
    assert FormPolicy.new(person(:pack_leader).user, form).show?

    lone = User.create!(email: "no-person@example.com", password: "Password1!")
    assert FormPolicy.new(lone, form).link?
    assert_not FormPolicy.new(lone, form).show?, "a login with no person"
    lone.update!(admin: true)
    assert FormPolicy.new(lone, form).show?, "an admin login with no person"
  end
end
