require "test_helper"
require_relative "../../support/intake_world"

# Who may choose a registration's guardian type, and who a manager may link
# as a guardian from the guardians step.
class Intake::GuardianTypeRulesTest < ActionDispatch::IntegrationTest
  include IntakeWorld
  include ActiveJob::TestHelper
  include Devise::Test::IntegrationHelpers

  setup do
    host! "localhost"
    build_intake_world
    @guardian_of = RelationshipType.create!(parent_label: "Guardian of", child_label: "Ward of", permission: :added_by_manager, guardianship: :minor)
    @carer_of = RelationshipType.create!(parent_label: "Carer of", child_label: "Cared for by", permission: :added_by_manager, guardianship: :consented)
  end

  def registration_params(type)
    { team_id: @northwind.id, title: "Families", opens_at: "2026-12-01T09:00", apply_team_ids: [ @juniors.id ], guardian_relationship_type_id: type&.id }
  end

  def picker_options
    css_select("select[name='intake_registration[guardian_relationship_type_id]'] option").map { |option| option["value"] }.compact_blank
  end

  test "a manager is offered only the guardian types they may add" do
    sign_in @leader.user
    with_intake { get new_intake_registration_path }

    assert_response :success
    assert_equal [ @guardian_of.id ], picker_options
  end

  test "a manager can't save a guardian type only admins add, or a consented one" do
    sign_in @leader.user
    [ @parent_of, @carer_of ].each do |type|
      with_intake do
        assert_no_difference -> { Intake::Registration.count } do
          post intake_registrations_path, params: { intake_registration: registration_params(type) }
        end
      end

      assert_response :unprocessable_content
      assert_select "select.is-invalid[name='intake_registration[guardian_relationship_type_id]']"
      assert_select ".invalid-feedback", text: /isn't one you may add/
    end

    with_intake { patch intake_registration_path(@registration.tap { |r| r.update!(guardian_relationship_type: nil) }), params: { intake_registration: { guardian_relationship_type_id: @parent_of.id } } }
    assert_response :unprocessable_content
    assert_nil @registration.reload.guardian_relationship_type
  end

  test "a manager can save a guardian type managers add" do
    sign_in @leader.user
    with_intake { post intake_registrations_path, params: { intake_registration: registration_params(@guardian_of) } }

    assert_equal @guardian_of, Intake::Registration.find_by!(title: "Families").guardian_relationship_type
  end

  test "an admin can choose any guardian type" do
    sign_in @admin.user
    with_intake { get new_intake_registration_path }
    assert_equal [ @carer_of, @guardian_of, @parent_of ].map(&:id), picker_options

    with_intake { post intake_registrations_path, params: { intake_registration: registration_params(@parent_of) } }
    assert_equal @parent_of, Intake::Registration.find_by!(title: "Families").guardian_relationship_type
  end

  test "a type an admin chose stays offered and saved when a manager edits the registration" do
    sign_in @leader.user
    with_intake { get edit_intake_registration_path(@registration) }
    assert_equal [ @guardian_of, @parent_of ].map(&:id), picker_options

    with_intake { patch intake_registration_path(@registration), params: { intake_registration: { title: "Join us", guardian_relationship_type_id: @parent_of.id } } }
    assert_redirected_to intake_registration_path(@registration)
    assert_equal [ "Join us", @parent_of ], [ @registration.reload.title, @registration.guardian_relationship_type ]
  end

  test "the guardians step refuses a person the manager can't see, as it does an unknown id" do
    young = create_intake_person("Sky", "Park", birthday: 12.years.ago.to_date)
    MembershipApplication.create!(person: young, team: @juniors, registration: @registration, source: :kiosk)
    outsider = create_intake_person("Robin", "Stranger", email: "robin.stranger@example.com")
    @registration.update!(guardian_relationship_type: @guardian_of)
    sign_in @leader.user

    alerts = [ outsider.neat_id, outsider.id, "per_madeup", SecureRandom.uuid ].map do |ref|
      with_intake { post intake_registration_guardians_path(@registration), params: { ward_id: young.id, guardian: ref } }
      flash[:alert]
    end

    assert_equal [ "No one on file has that login email or id." ], alerts.uniq
    assert_empty young.guardians

    with_intake { post intake_registration_guardians_path(@registration), params: { ward_id: young.id, guardian: "robin.stranger@example.com" } }
    assert_equal [ outsider ], young.guardians.to_a
  end

  def selected_type
    css_select("select[name='intake_registration[guardian_relationship_type_id]'] option[selected]").map { |option| option["value"] }.compact_blank
  end

  test "copying keeps the guardian type only for someone who may add it, and says when it was cleared" do
    sign_in @leader.user
    with_intake { get copy_intake_registration_path(@registration) }

    assert_response :success
    assert_empty selected_type
    assert_select ".alert", text: "The guardian type was cleared: only an admin can choose it. Pick another or ask an admin."

    @registration.update!(guardian_relationship_type: @guardian_of)
    with_intake { get copy_intake_registration_path(@registration) }

    assert_equal [ @guardian_of.id ], selected_type
    assert_select ".alert", text: /guardian type was cleared/, count: 0
  end

  test "an admin's copy keeps an admin-only guardian type" do
    sign_in @admin.user
    with_intake { get copy_intake_registration_path(@registration) }

    assert_equal [ @parent_of.id ], selected_type
    assert_select ".alert", text: /guardian type was cleared/, count: 0
  end

  test "a guardian confirmation the relationship rules refuse makes no login and says why" do
    young = create_intake_person("Sky", "Park", birthday: 12.years.ago.to_date)
    entry = @registration.entries.create!(first_name: "Sky", last_name: "Park", person: young, verified_at: Time.current, facts: { "team_ids" => [ @juniors.id ] })
    row = Intake::Enrollment.new(entry).name_guardian(ward: young, first_name: "Robin", last_name: "Park", email: "robin@example.com")
    token = row.issue_token!
    # An admin turned the type's guardianship off while the request waited.
    @parent_of.update_column(:guardianship, RelationshipType.guardianships[:none])

    assert_no_difference [ "User.count", "Person.count", "Relationship.count" ] do
      with_intake { post intake_guardian_confirmation_path, params: { token: token, password: "Password1!", password_confirmation: "Password1!" } }
    end

    assert_response :unprocessable_content
    assert_select ".alert", text: /Robin couldn't be linked as Sky's guardian/
    assert_nil row.reload.guardian_confirmed_at
  end

  test "Confirm as guardian links the person the request names, and only them, though the manager can't see them" do
    young = create_intake_person("Sky", "Park", birthday: 12.years.ago.to_date)
    MembershipApplication.create!(person: young, team: @juniors, registration: @registration, source: :kiosk)
    named = create_intake_person("Robin", "Park")
    outsider = create_intake_person("Robin", "Stranger")
    entry = @registration.entries.create!(first_name: "Sky", last_name: "Park", person: young, verified_at: Time.current, facts: { "team_ids" => [ @juniors.id ] })
    row = entry.household_members.create!(role: :guardian, facts: { "ward_id" => young.id, "person_id" => named.id, "manager_confirms" => true,
      "first_name" => "Robin", "last_name" => "Park" })
    @registration.update!(guardian_relationship_type: @guardian_of)
    sign_in @leader.user

    with_intake { post intake_registration_guardians_path(@registration), params: { ward_id: young.id, row_id: row.id, guardian: outsider.id } }
    assert_equal "No one on file has that login email or id.", flash[:alert]

    with_intake { post intake_registration_guardians_path(@registration), params: { ward_id: young.id, row_id: row.id, guardian: named.id } }
    assert_equal [ named ], young.guardians.to_a
  end

  test "a manager can't link a guardian by hand with a type only admins add, or a consented one; an admin can" do
    young = create_intake_person("Sky", "Park", birthday: 12.years.ago.to_date)
    MembershipApplication.create!(person: young, team: @juniors, registration: @registration, source: :kiosk)
    robin = create_intake_person("Robin", "Park", email: "robin.park@example.com")
    sign_in @leader.user

    [ @parent_of, @carer_of ].each do |type|
      @registration.update!(guardian_relationship_type: type)
      assert_no_difference [ "Relationship.count", "Intake::HouseholdMember.count" ] do
        with_intake { post intake_registration_guardians_path(@registration), params: { ward_id: young.id, guardian: "robin.park@example.com" } }
      end
      assert_equal "Only an admin can link guardians with #{type.identifier_name}.", flash[:alert]
    end

    sign_in @admin.user
    with_intake { post intake_registration_guardians_path(@registration), params: { ward_id: young.id, guardian: "robin.park@example.com" } }
    assert_equal [ robin ], young.guardians.to_a
  end

  test "copying a registration whose type stopped making guardians says so" do
    @parent_of.update_column(:guardianship, RelationshipType.guardianships[:none])
    sign_in @admin.user
    with_intake { get copy_intake_registration_path(@registration) }

    assert_empty selected_type
    assert_select ".alert", text: "The guardian type was cleared: it no longer makes guardians. Pick another."
  end

  test "a manager who can't add the type sees who links guardians instead of buttons that would fail" do
    young = create_intake_person("Sky", "Park", birthday: 12.years.ago.to_date)
    MembershipApplication.create!(person: young, team: @juniors, registration: @registration, source: :kiosk)
    entry = @registration.entries.create!(first_name: "Sky", last_name: "Park", person: young, verified_at: Time.current, facts: { "team_ids" => [ @juniors.id ] })
    entry.household_members.create!(role: :guardian, facts: { "ward_id" => young.id, "person_id" => @admin.id, "manager_confirms" => true,
      "first_name" => "Robin", "last_name" => "Park" })
    sign_in @leader.user

    with_intake { get applications_team_path(@juniors) }
    assert_select "input[type=submit][value='Confirm as guardian']", 0
    assert_select "input[type=submit][value='Link a guardian on file']", 0
    assert_select ".badge", text: "Waiting for an admin to confirm Robin Park"
    assert_match "An admin links guardians with #{@parent_of.identifier_name}.", response.body

    @registration.update!(guardian_relationship_type: @guardian_of)
    with_intake { get applications_team_path(@juniors) }
    assert_select "input[type=submit][value='Confirm as guardian']", 1
    assert_select "input[type=submit][value='Link a guardian on file']", 1
    assert_select ".badge", text: "Waiting for a manager to confirm Robin Park"
  end

  test "a sub-team's manager who doesn't run the registration is pointed to its team's managers" do
    young = create_intake_person("Sky", "Park", birthday: 12.years.ago.to_date)
    MembershipApplication.create!(person: young, team: @juniors, registration: @registration, source: :kiosk)
    entry = @registration.entries.create!(first_name: "Sky", last_name: "Park", person: young, verified_at: Time.current, facts: { "team_ids" => [ @juniors.id ] })
    entry.household_members.create!(role: :guardian, facts: { "ward_id" => young.id, "person_id" => @admin.id, "manager_confirms" => true,
      "first_name" => "Robin", "last_name" => "Park" })
    @registration.update!(guardian_relationship_type: @guardian_of)
    sign_in @juniors_leader.user

    with_intake { get applications_team_path(@juniors) }
    assert_select "input[type=submit][value='Confirm as guardian']", 0
    assert_select "input[type=submit][value='Link a guardian on file']", 0
    assert_select ".badge", text: "Waiting for Northwind's managers to confirm Robin Park"
    assert_match "Northwind&#39;s managers link guardians.", response.body
    assert_no_match "An admin links guardians", response.body
  end
end
