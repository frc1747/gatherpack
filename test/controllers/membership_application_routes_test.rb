require "test_helper"

class MembershipApplicationsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    host! "localhost"
    @team = teams(:one)
    @team.update!(join_permission: :requires_approval)

    @applicant = people(:two)
    Membership.where(person: @applicant).destroy_all
    @application = MembershipApplication.create!(person: @applicant, team: @team)

    @manager = Person.create!(first_name: "Carol", last_name: "Carter", display_name: "Carol Carter",
      user: User.create!(email: "manager@example.com", password: "password123"))
    Membership.create!(person: @manager, team: @team, manager: true)

    users(:one).update!(admin: true)
  end

  test "applicant sees a pending application on both routes without review buttons" do
    sign_in @applicant.user

    each_show_path do |path|
      get path
      assert_response :success
      assert_review_buttons false
    end
  end

  test "team manager sees review buttons on both routes" do
    sign_in @manager.user

    each_show_path do |path|
      get path
      assert_response :success
      assert_review_buttons true
    end
  end

  test "admin sees review buttons on both routes" do
    sign_in users(:one)

    each_show_path do |path|
      get path
      assert_response :success
      assert_review_buttons true
    end
  end

  test "reviewed application has no review buttons on either route" do
    @application.deny!
    sign_in users(:one)

    each_show_path do |path|
      get path
      assert_response :success
      assert_review_buttons false
    end
  end

  test "approving through the link on the person route adds the membership" do
    sign_in @manager.user

    get person_membership_application_path(@applicant, @application)
    link = css_select("a.btn-success[data-turbo-method='patch']").first
    patch link["href"]

    assert_redirected_to team_memberships_path(@team)
    assert @application.reload.approved?
    assert Membership.exists?(person: @applicant, team: @team)
  end

  private

  def each_show_path
    yield team_membership_application_path(@team, @application)
    yield person_membership_application_path(@applicant, @application)
  end

  def assert_review_buttons(shown)
    count = shown ? 1 : 0
    assert_select "a[href=?]", team_membership_application_path(@team, @application, status: "approved"), text: "Approve", count: count
    assert_select "a[href=?]", team_membership_application_path(@team, @application, status: "denied"), text: "Deny", count: count
    assert_select "a", text: /\A(Approve|Deny)\z/, count: count * 2
  end
end
