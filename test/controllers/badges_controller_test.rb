require "test_helper"
require_relative "../support/settings_test_helper"

class BadgesControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include SettingsTestHelper

  REFUSED_HOLDERS = "Some people weren't added: you can't give them this badge. Only admins can give a badge to themselves."

  setup do
    host! "localhost"
    @team = Team.create!(name: "Den A", team_type: team_types(:one))
    @admin = create_person("admin", admin: true)
    @manager = create_person("manager", team: @team, manager: true)
    @member = create_person("member", team: @team)
    @volunteer = Badge.create!(name: "Volunteer", color: "#000000", short: "B", badge_type: badge_types(:one), permission: :added_by_admin_or_self)
  end

  test "a member can't edit a self-assignable badge" do
    sign_in @member.user

    patch badge_path(@volunteer), params: { badge: { permission: "added_by_admin", name: "Renamed", person_ids: [ @member.id ] } }

    @volunteer.reload
    assert_equal "added_by_admin_or_self", @volunteer.permission,
      "member changed the badge's permission to #{@volunteer.permission}, " \
      "name '#{@volunteer.name}', holders #{@volunteer.people.map(&:first_name).inspect}"
    assert_equal "Volunteer", @volunteer.name
    assert_empty @volunteer.people
  end

  test "a member can't delete a self-assignable badge" do
    BadgeAssignment.create!(badge: @volunteer, person: @manager)
    sign_in @member.user

    delete badge_path(@volunteer)

    assert Badge.exists?(@volunteer.id), "member deleted the badge and every holder's assignment"
  end

  test "a member sees no edit or delete buttons on a self-assignable badge, but can take it" do
    sign_in @member.user

    get badge_path(@volunteer)

    assert_response :success
    assert_select "a", text: "Edit", count: 0
    assert_select "a", text: "Delete", count: 0
    assert_select "a[href='#{badge_badge_assignments_path(@volunteer)}']"
  end

  test "a team's manager edits the team's badge" do
    badge = Badge.create!(name: "Patrol Leader", color: "#000000", short: "B", badge_type: badge_types(:one), team: @team, permission: :added_by_manager)
    sign_in @manager.user

    patch badge_path(badge), params: { badge: { name: "Senior Patrol Leader" } }

    assert_equal "Senior Patrol Leader", badge.reload.name
  end

  test "a team's manager can't move its badge to a team they don't manage" do
    other_team = Team.create!(name: "Den B", team_type: team_types(:one))
    badge = Badge.create!(name: "Patrol Leader", color: "#000000", short: "B", badge_type: badge_types(:one), team: @team, permission: :added_by_manager)
    sign_in @manager.user

    patch badge_path(badge), params: { badge: { team_id: other_team.id } }

    assert_equal @team, badge.reload.team
  end

  test "a team's manager can't edit or delete an admin-only badge" do
    badge = Badge.create!(name: "Recognition", color: "#000000", short: "B", badge_type: badge_types(:one), team: @team, permission: :added_by_admin_or_self)
    sign_in @manager.user

    patch badge_path(badge), params: { badge: { name: "Renamed" } }
    assert_equal "Recognition", badge.reload.name

    delete badge_path(badge)
    assert Badge.exists?(badge.id)
  end

  test "a team's manager is offered only the kinds and teams they may set" do
    badge = Badge.create!(name: "Patrol Leader", color: "#000000", short: "B", badge_type: badge_types(:one), team: @team, permission: :added_by_manager)
    sign_in @manager.user

    get edit_badge_path(badge)

    assert_response :success
    assert_select "select#badge_permission option", count: BadgePolicy::MANAGED_PERMISSIONS.size
    assert_select "select#badge_permission option[value=added_by_admin]", count: 0
    assert_match(/scope=managed_teams\b/, response.body)
  end

  test "an admin is offered every kind and team" do
    sign_in @admin.user

    get edit_badge_path(@volunteer)

    assert_select "select#badge_permission option", count: Badge.permissions.size
    assert_match(/scope=teams\b/, response.body)
  end

  test "an admin edits and deletes a badge" do
    sign_in @admin.user

    patch badge_path(@volunteer), params: { badge: { name: "Helper", person_ids: [ @member.id ] } }
    assert_equal "Helper", @volunteer.reload.name
    assert_equal [ @member ], @volunteer.people.to_a

    delete badge_path(@volunteer)
    assert_not Badge.exists?(@volunteer.id)
  end

  test "with managers-only off, a manager adds themselves through the badge's holders" do
    badge = create_managed_badge
    sign_in @manager.user

    with_settings(badges_managers_only: "false") do
      patch badge_path(badge), params: { badge: { person_ids: [ @manager.id, @member.id ] } }
      assert_nil flash[:alert]

      post badges_path, params: { badge: new_badge_params(person_ids: [ @manager.id ]) }
      assert_nil flash[:alert]
    end

    assert_equal [ @manager, @member ].sort_by(&:id), badge.people.sort_by(&:id)
    assert_equal [ @manager ], Badge.find_by!(name: "Cook").people.to_a
  end

  # A kind the manager may create but not change afterwards.
  test "with managers-only off, holders sent with a new badge are saved whatever its kind" do
    sign_in @manager.user

    with_settings(badges_managers_only: "false") do
      post badges_path, params: { badge: new_badge_params(permission: "added_by_admin_or_self", person_ids: [ @member.id ]) }
    end

    assert_equal [ @member ], Badge.find_by!(name: "Cook").people.to_a
  end

  %w[ added_by_manager added_by_manager_or_self added_by_current_member has_account ].each do |permission|
    test "with managers-only on, a manager can't add themselves to a #{permission} badge's holders" do
      badge = create_managed_badge(permission)
      sign_in @manager.user

      with_settings(badges_managers_only: "true") do
        patch badge_path(badge), params: { badge: { person_ids: [ @manager.id, @member.id ] } }
        assert_equal REFUSED_HOLDERS, flash[:alert]
        assert_equal [ @member ], badge.people.reload.to_a

        post badges_path, params: { badge: new_badge_params(permission: permission, person_ids: [ "", @manager.id, @member.id ]) }
        assert_equal REFUSED_HOLDERS, flash[:alert]
      end

      assert_equal [ @member ], Badge.find_by!(name: "Cook").people.to_a
      assert_not BadgeAssignment.exists?(person: @manager)
    end
  end

  %w[ false true ].each do |setting|
    test "with managers-only #{setting}, an unusable id among the holders saves nothing" do
      badge = create_managed_badge
      BadgeAssignment.create!(badge: badge, person: @member)

      with_settings(badges_managers_only: setting) do
        [ [ "per_abc123" ], [ "nonsense" ], [ @manager.id, "nonsense" ], [ SecureRandom.uuid ] ].each do |ids|
          # A request that ends in 404 keeps no session, so sign in for each.
          sign_in @manager.user
          patch badge_path(badge), params: { badge: { name: "Renamed", person_ids: ids } }
          assert_response :not_found, ids.inspect

          sign_in @manager.user
          assert_no_difference -> { Badge.count }, ids.inspect do
            post badges_path, params: { badge: new_badge_params(person_ids: ids) }
          end
          assert_response :not_found, ids.inspect
        end
      end

      assert_equal "Patrol Leader", badge.reload.name
      assert_equal [ @member ], badge.people.to_a
    end
  end

  test "with managers-only on, writing an id differently doesn't add oneself" do
    badge = create_managed_badge
    sign_in @manager.user

    with_settings(badges_managers_only: "true") do
      [ @manager.id.upcase, @manager.id.delete("-"), "{#{@manager.id}}" ].each do |id|
        patch badge_path(badge), params: { badge: { person_ids: [ id ] } }
        assert_not BadgeAssignment.exists?(person: @manager), id
      end
    end
  end

  test "with managers-only on, a manager keeps and drops the badge they hold through its holders" do
    badge = create_managed_badge
    BadgeAssignment.create!(badge: badge, person: @manager)
    sign_in @manager.user

    with_settings(badges_managers_only: "true") do
      patch badge_path(badge), params: { badge: { person_ids: [ @manager.id, @member.id ] } }
      assert_nil flash[:alert]
      assert_equal [ @manager, @member ].sort_by(&:id), badge.people.reload.sort_by(&:id)

      patch badge_path(badge), params: { badge: { person_ids: [ @member.id ] } }
      assert_equal [ @member ], badge.people.reload.to_a
    end
  end

  test "with managers-only on, an admin adds themselves through the badge's holders" do
    sign_in @admin.user

    with_settings(badges_managers_only: "true") do
      patch badge_path(@volunteer), params: { badge: { person_ids: [ @admin.id ] } }
      # An admin who isn't on the team, so a badge without one.
      post badges_path, params: { badge: new_badge_params(permission: "added_by_admin_or_self", person_ids: [ @admin.id ]).merge(team_id: "") }
      assert_nil flash[:alert]
    end

    assert_equal [ @admin ], @volunteer.people.to_a
    assert_equal [ @admin ], Badge.find_by!(name: "Cook").people.to_a
  end

  private

  def create_managed_badge(permission = "added_by_manager")
    Badge.create!(name: "Patrol Leader", color: "#000000", short: "B", badge_type: badge_types(:one), team: @team, permission: permission)
  end

  def new_badge_params(permission: "added_by_manager", person_ids:)
    { name: "Cook", color: "#000000", short: "B", badge_type_id: badge_types(:one).id, team_id: @team.id, permission: permission, person_ids: person_ids }
  end

  def create_person(name, team: nil, manager: false, admin: false)
    user = User.create!(email: "#{name}@example.com", password: "Password1!", admin: admin)
    person = Person.create!(user: user, first_name: name.titleize, last_name: "Test")
    Membership.create!(person: person, team: team, manager: manager) if team
    person
  end
end
