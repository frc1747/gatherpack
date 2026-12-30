require "test_helper"

class MembershipApplicationsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    host! "localhost"
    @team = teams(:one)
    @team.update!(join_permission: :requires_approval)
    @person = Person.create!(first_name: "Carol", last_name: "Carter", display_name: "Carol Carter")
    @application = MembershipApplication.create!(team: @team, person: @person)

    memberships(:one).update!(manager: true)
    sign_in users(:one)
  end

  test "a manager approves a pending application" do
    decide "approved"

    assert_redirected_to team_memberships_path(@team)
    assert_equal "Application approved.", flash[:notice]
    assert @application.reload.approved?
    assert Membership.exists?(team: @team, person: @person)
  end

  test "a manager denies a pending application" do
    decide "denied"

    assert_redirected_to team_memberships_path(@team)
    assert_equal "Application denied.", flash[:notice]
    assert @application.reload.denied?
    assert_not Membership.exists?(team: @team, person: @person)
  end

  test "approving a denied application is refused" do
    decide "denied"

    assert_no_difference "Membership.count" do
      decide "approved"
    end

    assert_already_decided
    assert @application.reload.denied?
  end

  test "approving twice creates one membership" do
    decide "approved"

    assert_no_difference "Membership.count" do
      decide "approved"
    end

    assert_already_decided
    assert_equal 1, Membership.where(team: @team, person: @person).count
    assert @application.reload.approved?
  end

  test "denying an approved application is refused" do
    decide "approved"

    assert_no_difference "Membership.count" do
      decide "denied"
    end

    assert_already_decided
    assert @application.reload.approved?
    assert Membership.exists?(team: @team, person: @person)
  end

  private

  def decide(status)
    patch team_membership_application_path(@team, @application), params: { status: status }
  end

  def assert_already_decided
    assert_response :see_other
    assert_redirected_to team_memberships_path(@team)
    assert_equal "This application was already decided.", flash[:alert]
  end
end
