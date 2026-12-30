require "test_helper"
require_relative "../support/settings_test_helper"

class BadgeAssignmentsControllerSecTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include SettingsTestHelper
  include ActionView::RecordIdentifier

  # Kinds members may take for themselves.
  SELF_KINDS = %i[ added_by_admin_or_self added_by_manager_or_self has_account added_by_current_member ].freeze

  setup do
    host! "localhost"
    @team = Team.create!(name: "Den A", team_type: team_types(:one))
    @admin = create_person("admin", admin: true)
    @member = create_person("member", team: @team)
    @volunteer = create_badge("Volunteer", :added_by_admin_or_self)
    @recognition = create_badge("Recognition", :added_by_admin)
  end

  test "a member can't move their own assignment onto an admin-only badge" do
    sign_in @member.user
    post badge_badge_assignments_path(@volunteer), params: { badge_assignment: { person_id: @member.id } }
    assignment = BadgeAssignment.find_by!(badge: @volunteer, person: @member)

    patch badge_badge_assignment_path(@volunteer, assignment), params: { badge_assignment: { badge_id: @recognition.id } }

    assert_not BadgeAssignment.exists?(badge: @recognition, person: @member),
      "member moved their self-assigned assignment onto the admin-only badge '#{@recognition.name}'"
    assert_equal @volunteer, assignment.reload.badge
  end

  test "an assignment is only found under its own badge" do
    assignment = BadgeAssignment.create!(badge: @recognition, person: @member)
    sign_in @admin.user

    get badge_badge_assignment_path(@volunteer, assignment)

    assert_response :not_found
  end

  test "an admin can still move an assignment to someone else" do
    other = create_person("other", team: @team)
    assignment = BadgeAssignment.create!(badge: @volunteer, person: @member)
    sign_in @admin.user

    patch badge_badge_assignment_path(@volunteer, assignment), params: { badge_assignment: { person_id: other.id } }

    assert_equal other, assignment.reload.person
    assert_equal @volunteer, assignment.badge
  end

  test "a member can't give a self-assignable badge to someone else" do
    outsider = create_person("outsider", team: Team.create!(name: "Den B", team_type: team_types(:one)))
    sign_in @member.user

    post badge_badge_assignments_path(@volunteer), params: { badge_assignment: { person_id: outsider.id } }

    assert_not BadgeAssignment.exists?(badge: @volunteer, person: outsider),
      "member assigned a self-assignable badge to a member of another team"
  end

  test "a member can't remove a teammate's self-assignable badge" do
    teammate = create_person("teammate", team: @team)
    assignment = BadgeAssignment.create!(badge: @volunteer, person: teammate)
    sign_in @member.user

    delete badge_badge_assignment_path(@volunteer, assignment)

    assert BadgeAssignment.exists?(assignment.id), "member removed a teammate's badge assignment"
  end

  test "a member can't move their own assignment to someone else" do
    teammate = create_person("teammate", team: @team)
    assignment = BadgeAssignment.create!(badge: @volunteer, person: @member)
    sign_in @member.user

    patch badge_badge_assignment_path(@volunteer, assignment), params: { badge_assignment: { person_id: teammate.id } }

    assert_equal @member, assignment.reload.person
  end

  test "a member takes a self-assignable badge, sees it and gives it back" do
    sign_in @member.user

    get new_badge_badge_assignment_path(@volunteer)
    assert_response :success
    assert_match(/scope=me\b/, response.body)

    post badge_badge_assignments_path(@volunteer), params: { badge_assignment: { person_id: @member.id } }
    assignment = BadgeAssignment.find_by!(badge: @volunteer, person: @member)

    get badge_badge_assignments_path(@volunteer)
    assert_response :success
    assert_select "#badge_assignments a", text: @member.identifier_name

    get badge_badge_assignment_path(@volunteer, assignment)
    assert_select "a.btn-danger", text: "Delete"

    assert_difference -> { BadgeAssignment.count }, -1 do
      delete badge_badge_assignment_path(@volunteer, assignment)
    end
  end

  test "a member of the team takes its member badge, but not for a teammate" do
    teammate = create_person("teammate", team: @team)
    badge = create_badge("Crew", :added_by_current_member, team: @team)
    sign_in @member.user

    post badge_badge_assignments_path(badge), params: { badge_assignment: { person_id: teammate.id } }
    assert_not BadgeAssignment.exists?(badge: badge, person: teammate)

    post badge_badge_assignments_path(badge), params: { badge_assignment: { person_id: @member.id } }
    assert BadgeAssignment.exists?(badge: badge, person: @member)
  end

  test "a member may take a self-assignable badge but sees no delete button on a teammate's" do
    teammate = create_person("teammate", team: @team)
    assignment = BadgeAssignment.create!(badge: @volunteer, person: teammate)
    sign_in @member.user

    get badge_badge_assignments_path(@volunteer)
    assert_response :success
    assert_match "Add people", response.body

    get badge_badge_assignment_path(@volunteer, assignment)
    assert_response :success
    assert_select "a", text: "Delete", count: 0
  end

  test "a member sees no assignment controls on an admin-only badge" do
    teammate = create_person("teammate", team: @team)
    assignment = BadgeAssignment.create!(badge: @recognition, person: teammate)
    sign_in @member.user

    get badge_badge_assignments_path(@recognition)
    assert_response :success
    assert_no_match "Add people", response.body

    get badge_badge_assignment_path(@recognition, assignment)
    assert_response :success
    assert_select "a", text: "Delete", count: 0
  end

  test "a manager gives a manager-or-self badge without a team to the people they manage" do
    manager = create_person("manager", team: @team, manager: true)
    first_aid = create_badge("First Aid", :added_by_manager_or_self)
    sign_in manager.user

    get new_badge_badge_assignment_path(first_aid)
    assert_match(/scope=managed_people\b/, response.body)

    post badge_badge_assignments_path(first_aid), params: { badge_assignment: { person_id: @member.id } }
    assignment = BadgeAssignment.find_by!(badge: first_aid, person: @member)

    delete badge_badge_assignment_path(first_aid, assignment)
    assert_not BadgeAssignment.exists?(assignment.id)
  end

  test "a manager can't give a manager-or-self badge to someone they don't manage" do
    manager = create_person("manager", team: @team, manager: true)
    outsider = create_person("outsider", team: Team.create!(name: "Den B", team_type: team_types(:one)))
    first_aid = create_badge("First Aid", :added_by_manager_or_self)
    sign_in manager.user

    post badge_badge_assignments_path(first_aid), params: { badge_assignment: { person_id: outsider.id } }

    assert_not BadgeAssignment.exists?(badge: first_aid, person: outsider)
  end

  test "a team's manager sees and removes its badge from someone who has left the team" do
    manager = create_person("manager", team: @team, manager: true)
    badge = create_badge("Patrol Leader", :added_by_manager, team: @team)
    assignment = BadgeAssignment.create!(badge: badge, person: @member)
    # Leaving a team now removes its badges, so delete the membership without
    # callbacks to get an assignment left over from before that rule.
    Membership.where(person: @member).delete_all
    sign_in manager.user

    get badge_badge_assignments_path(badge)
    assert_select "#badge_assignments a", text: @member.identifier_name

    delete badge_badge_assignment_path(badge, assignment)
    assert_not BadgeAssignment.exists?(assignment.id)
  end

  test "an admin-only badge is only given and taken by admins" do
    sign_in @member.user
    post badge_badge_assignments_path(@recognition), params: { badge_assignment: { person_id: @member.id } }
    assert_not BadgeAssignment.exists?(badge: @recognition, person: @member)
    sign_out :user

    sign_in @admin.user
    post badge_badge_assignments_path(@recognition), params: { badge_assignment: { person_id: @member.id } }
    assignment = BadgeAssignment.find_by!(badge: @recognition, person: @member)
    delete badge_badge_assignment_path(@recognition, assignment)
    assert_not BadgeAssignment.exists?(assignment.id)
  end

  test "a team's manager gives its badge to a member and takes it back" do
    manager = create_person("manager", team: @team, manager: true)
    badge = create_badge("Patrol Leader", :added_by_manager, team: @team)
    sign_in manager.user

    post badge_badge_assignments_path(badge), params: { badge_assignment: { person_id: @member.id } }
    assignment = BadgeAssignment.find_by!(badge: badge, person: @member)

    delete badge_badge_assignment_path(badge, assignment)
    assert_not BadgeAssignment.exists?(assignment.id)
  end

  SELF_KINDS.each do |permission|
    test "with managers-only off, a member takes a #{permission} badge" do
      badge = create_badge("Crew", permission, team: @team)
      sign_in @member.user

      with_settings(badges_managers_only: "false") do
        post badge_badge_assignments_path(badge), params: { badge_assignment: { person_id: @member.id } }
      end

      assert BadgeAssignment.exists?(badge: badge, person: @member)
    end

    test "with managers-only on, a member can't take a #{permission} badge" do
      badge = create_badge("Crew", permission, team: @team)
      sign_in @member.user

      with_settings(badges_managers_only: "true") do
        assert_no_difference -> { BadgeAssignment.count } do
          post badge_badge_assignments_path(badge), params: { badge_assignment: { person_id: @member.id } }
          post badge_badge_assignments_path(badge, format: :turbo_stream), params: { badge_assignment: { person_id: @member.id } }
        end

        get new_badge_badge_assignment_path(badge)
        assert_not_equal 200, response.status

        get badge_badge_assignments_path(badge)
        assert_response :success
        assert_no_match "Add people", response.body

        get badge_path(badge)
        assert_select "a", text: "Manage Assignments", count: 0
      end
    end

    test "with managers-only on, a member still holds and gives back a #{permission} badge" do
      badge = create_badge("Crew", permission, team: @team)
      assignment = BadgeAssignment.create!(badge: badge, person: @member)
      sign_in @member.user

      with_settings(badges_managers_only: "true") do
        get badge_badge_assignments_path(badge)
        assert_select "#badge_assignments a", text: @member.identifier_name
        assert_select "#badge_assignments button[title=?]", "Remove #{@member.identifier_name}"

        get badge_badge_assignment_path(badge, assignment)
        assert_select "a.btn-danger", text: "Delete"
        assert BadgeAssignment.exists?(assignment.id)

        get badge_path(badge)
        assert_select "a[href=?]", badge_badge_assignments_path(badge), text: "Manage Assignments"

        assert_difference -> { BadgeAssignment.count }, -1 do
          delete badge_badge_assignment_path(badge, assignment)
        end
      end
    end
  end

  test "holding a badge one can't remove doesn't offer its assignments" do
    BadgeAssignment.create!(badge: @recognition, person: @member)
    sign_in @member.user

    with_settings(badges_managers_only: "true") do
      get badge_path(@recognition)
    end

    assert_response :success
    assert_select "a", text: "Manage Assignments", count: 0
  end

  test "with managers-only on, a manager can't give themselves a badge they manage" do
    manager = create_person("manager", team: @team, manager: true)
    badges = [
      create_badge("First Aid", :added_by_manager_or_self),
      create_badge("Cook", :added_by_manager_or_self, team: @team),
      create_badge("Patrol Leader", :added_by_manager, team: @team)
    ]
    sign_in manager.user

    with_settings(badges_managers_only: "true") do
      badges.each do |badge|
        assert_no_difference -> { BadgeAssignment.count }, badge.name do
          post badge_badge_assignments_path(badge), params: { badge_assignment: { person_id: manager.id } }
        end
      end
    end
  end

  test "with managers-only on, a manager still gives a manager-or-self badge without a team to the people they manage" do
    manager = create_person("manager", team: @team, manager: true)
    first_aid = create_badge("First Aid", :added_by_manager_or_self)
    sign_in manager.user

    with_settings(badges_managers_only: "true") do
      get new_badge_badge_assignment_path(first_aid)
      assert_response :success

      post badge_badge_assignments_path(first_aid), params: { badge_assignment: { person_id: @member.id } }
    end

    assert BadgeAssignment.exists?(badge: first_aid, person: @member)
  end

  test "with managers-only on, a manager can't add a self badge to themselves from the person form" do
    manager = create_person("manager", team: @team, manager: true)
    sign_in manager.user

    with_settings(badges_managers_only: "true") do
      patch person_path(manager), params: { person: { badge_ids: [ @volunteer.id ] } }
    end

    assert_not BadgeAssignment.exists?(badge: @volunteer, person: manager)
  end

  %w[ false true ].each do |setting|
    test "with managers-only #{setting}, the person form still removes one's own badge, and keeps those asked for" do
      manager = create_person("manager", team: @team, manager: true)
      dropped = create_badge("First Aid", :added_by_manager_or_self)
      kept = create_badge("Cook", :added_by_manager_or_self)
      # Manageable as before with the setting off, but not asked for.
      unasked = create_badge("Driver", :added_by_manager_or_self)
      [ dropped, kept, @recognition ].each { |badge| BadgeAssignment.create!(badge: badge, person: manager) }
      sign_in manager.user

      with_settings(badges_managers_only: setting) do
        patch person_path(manager), params: { person: { badge_ids: [ kept.id ] } }
      end

      # The admin-only badge isn't theirs to remove.
      assert_equal [ kept, @recognition ].sort_by(&:id), manager.reload.badges.sort_by(&:id)
      assert_not BadgeAssignment.exists?(badge: unasked, person: manager)
    end
  end

  %w[ false true ].each do |setting|
    test "with managers-only #{setting}, a manager is offered themselves only if they may take the badge" do
      manager = create_person("manager", team: @team, manager: true)
      team_badge = create_badge("Patrol Leader", :added_by_manager, team: @team)
      first_aid = create_badge("First Aid", :added_by_manager_or_self)
      offered = setting == "false" ? 1 : 0
      sign_in manager.user

      with_settings(badges_managers_only: setting) do
        [ team_badge, first_aid ].each do |badge|
          get badge_badge_assignments_path(badge)
          assert_select "##{dom_id(@member, :candidate)}", 1, badge.name
          assert_select "##{dom_id(manager, :candidate)}", offered, badge.name

          get candidates_badge_badge_assignments_path(badge, candidate_q: "Manager")
          assert_response :success
          assert_select "##{dom_id(manager, :candidate)}", offered, badge.name
        end

        get new_badge_badge_assignment_path(first_aid)
        assert_match(/scope=managed_people\b/, response.body)
        assert_equal offered == 1, response.body.match?(/scope=managed_people(\+|%20)me\b/)
      end
    end

    test "with managers-only #{setting}, an admin is offered themselves" do
      sign_in @admin.user

      with_settings(badges_managers_only: setting) do
        get badge_badge_assignments_path(@volunteer)
      end

      assert_select "##{dom_id(@admin, :candidate)}", 1
    end

    test "with managers-only #{setting}, a manager moves their own assignment to someone they may give it to" do
      manager = create_person("manager", team: @team, manager: true)
      badge = create_badge("Patrol Leader", :added_by_manager, team: @team)
      assignment = BadgeAssignment.create!(badge: badge, person: manager)
      sign_in manager.user

      with_settings(badges_managers_only: setting) do
        patch badge_badge_assignment_path(badge, assignment), params: { badge_assignment: { person_id: @member.id } }
      end

      assert_equal @member, assignment.reload.person
    end

    test "with managers-only #{setting}, moving someone's assignment onto oneself follows the setting" do
      manager = create_person("manager", team: @team, manager: true)
      badge = create_badge("Patrol Leader", :added_by_manager, team: @team)
      assignment = BadgeAssignment.create!(badge: badge, person: @member)
      sign_in manager.user

      with_settings(badges_managers_only: setting) do
        patch badge_badge_assignment_path(badge, assignment), params: { badge_assignment: { person_id: manager.id } }
      end

      assert_equal setting == "false" ? manager : @member, assignment.reload.person
    end

    test "with managers-only #{setting}, a member can't move their own assignment to a teammate" do
      teammate = create_person("teammate", team: @team)
      assignment = BadgeAssignment.create!(badge: @volunteer, person: @member)
      sign_in @member.user

      with_settings(badges_managers_only: setting) do
        patch badge_badge_assignment_path(@volunteer, assignment), params: { badge_assignment: { person_id: teammate.id } }
      end

      assert_equal @member, assignment.reload.person
    end
  end

  test "with managers-only on, a manager with nobody else on the team isn't offered the add panel" do
    solo = create_person("solo", team: Team.create!(name: "Den C", team_type: team_types(:one)), manager: true)
    badge = create_badge("Quartermaster", :added_by_manager, team: solo.teams.first)
    sign_in solo.user

    with_settings(badges_managers_only: "true") do
      get badge_badge_assignments_path(badge)
      assert_response :success
      assert_no_match "Add people", response.body

      get new_badge_badge_assignment_path(badge)
      assert_not_equal 200, response.status
    end
  end

  test "with managers-only on, a manager with nobody else on the team still reaches and removes a departed holder" do
    solo = create_person("solo", team: Team.create!(name: "Den C", team_type: team_types(:one)), manager: true)
    badge = create_badge("Quartermaster", :added_by_manager, team: solo.teams.first)
    assignment = BadgeAssignment.create!(badge: badge, person: solo)
    assignment.update_columns(person_id: @member.id)
    sign_in solo.user

    with_settings(badges_managers_only: "true") do
      get badge_path(badge)
      assert_select "a[href=?]", badge_badge_assignments_path(badge), text: "Manage Assignments"

      get badge_badge_assignments_path(badge)
      assert_select "#badge_assignments button[title=?]", "Remove #{@member.identifier_name}"

      assert_difference -> { BadgeAssignment.count }, -1 do
        delete badge_badge_assignment_path(badge, assignment)
      end
    end
  end

  test "with managers-only on, an admin and a team's manager give badges as before" do
    manager = create_person("manager", team: @team, manager: true)
    badge = create_badge("Crew", :added_by_current_member, team: @team)

    with_settings(badges_managers_only: "true") do
      sign_in manager.user
      post badge_badge_assignments_path(badge), params: { badge_assignment: { person_id: @member.id } }
      sign_out :user

      sign_in @admin.user
      post badge_badge_assignments_path(@volunteer), params: { badge_assignment: { person_id: @admin.id } }
    end

    assert BadgeAssignment.exists?(badge: badge, person: @member)
    assert BadgeAssignment.exists?(badge: @volunteer, person: @admin)
  end

  private

  def create_person(name, team: nil, manager: false, admin: false)
    user = User.create!(email: "#{name}@example.com", password: "Password1!", admin: admin)
    person = Person.create!(user: user, first_name: name.titleize, last_name: "Test")
    Membership.create!(person: person, team: team, manager: manager) if team
    person
  end

  def create_badge(name, permission, team: nil)
    Badge.create!(name: name, color: "#000000", short: "B", badge_type: badge_types(:one), team: team, permission: permission)
  end
end
