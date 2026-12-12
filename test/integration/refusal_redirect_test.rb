require "test_helper"

class RefusalRedirectTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  NOTICE = "You are not allowed to do that"

  setup do
    host! "localhost"

    @team = Team.create!(name: "Den A", team_type: team_types(:one))
    @admin = create_person("admin@example.com", "Ada", "Admin", admin: true)
    @member = create_person("member@example.com", "Max", "Member")
    @teammate = create_person("teammate@example.com", "Tess", "Teammate")
  end

  test "a refused page that is its own referer goes to the root" do
    sign_in @member.user
    path = edit_person_path(@teammate)

    get path, headers: { "Referer" => "http://localhost#{path}" }

    assert_refused_to_root
  end

  test "a refused page with a query string that is its own referer goes to the root" do
    sign_in @member.user
    path = edit_person_path(@teammate, tab: "bio")

    get path, headers: { "Referer" => "http://localhost#{path}" }

    assert_refused_to_root
  end

  test "a referer that differs only by its query string is the same page" do
    sign_in @member.user
    path = edit_person_path(@teammate)

    get "#{path}?tab=bio", headers: { "Referer" => "http://localhost#{path}" }
    assert_refused_to_root

    get path, headers: { "Referer" => "http://localhost#{path}?tab=bio" }
    assert_refused_to_root
  end

  test "a refused HEAD request that is its own referer goes to the root" do
    sign_in @member.user
    path = edit_person_path(@teammate)

    head path, headers: { "Referer" => "http://localhost#{path}" }

    assert_redirected_to root_path
  end

  test "a refused change goes back to its own address when it came from there" do
    sign_in @member.user
    referer = "http://localhost#{person_path(@teammate)}"

    patch person_path(@teammate), params: { person: { first_name: "Changed" } }, headers: { "Referer" => referer }
    assert_refused_back_to referer

    assert_no_difference "Person.count" do
      delete person_path(@teammate), headers: { "Referer" => referer }
    end
    assert_refused_back_to referer
    assert_equal "Tess", @teammate.reload.first_name
  end

  test "a refused post goes back to its own address when it came from there" do
    sign_in @member.user
    referer = "http://localhost#{people_path}"

    assert_no_difference "Person.count" do
      post people_path, params: { person: { first_name: "New", last_name: "Person" } }, headers: { "Referer" => referer }
    end

    assert_refused_back_to referer
  end

  test "a refused PUT, PATCH or DELETE is followed with a GET, which goes to the root if refused too" do
    sign_in @member.user
    path = variable_path(variables(:one))
    referer = "http://localhost#{path}"

    %i[ put patch delete ].each do |verb|
      assert_no_difference "Variable.count" do
        public_send verb, path, headers: { "Referer" => referer }
      end
      assert_response :see_other
      assert_refused_back_to referer

      # A browser keeps the original referer across the redirect.
      follow_redirect!(headers: { "HTTP_REFERER" => referer })
      assert_equal "GET", request.request_method
      assert_refused_to_root
    end
  end

  test "a referer with extra slashes is the same page" do
    sign_in @member.user
    path = edit_person_path(@teammate)

    get path, headers: { "Referer" => "http://localhost#{path}/" }
    assert_refused_to_root

    get path, headers: { "Referer" => "http://localhost/#{path}" }
    assert_refused_to_root

    get "#{path}/", headers: { "Referer" => "http://localhost#{path}" }
    assert_refused_to_root
  end

  test "a refused page goes back to another page it came from" do
    sign_in @member.user
    referer = "http://localhost#{person_path(@teammate, tab: "bio")}"

    get edit_person_path(@teammate), headers: { "Referer" => referer }

    assert_redirected_to referer
    follow_redirect!
    assert_select ".alert", text: /#{NOTICE}/
  end

  test "a refused page without a referer goes to the root" do
    sign_in @member.user

    get edit_person_path(@teammate)

    assert_refused_to_root
  end

  test "a refused page with an off-site referer goes to the root" do
    sign_in @member.user

    get edit_person_path(@teammate), headers: { "Referer" => "http://elsewhere.example.com/page" }

    assert_refused_to_root
  end

  test "starting an impersonation goes back to the page it came from" do
    sign_in @admin.user
    referer = "http://localhost#{person_path(@member)}"

    post impersonate_person_path(@member), headers: { "Referer" => referer }

    assert_redirected_to referer
  end

  test "stopping an impersonation goes back to the page it came from" do
    sign_in @admin.user
    post impersonate_person_path(@member)
    referer = "http://localhost#{person_path(@member)}"

    post stop_impersonating_people_path, headers: { "Referer" => referer }

    assert_redirected_to referer
  end

  private

  def assert_refused_to_root
    assert_redirected_to root_path
    follow_redirect!
    assert_response :success
    assert_select ".alert", text: /#{NOTICE}/
  end

  # Not followed: the integration session would follow with the same referer,
  # and these addresses don't all answer a GET with a page.
  def assert_refused_back_to(referer)
    assert_redirected_to referer
    assert_equal NOTICE, flash[:notice]
  end

  def create_person(email, first, last, admin: false)
    user = User.create!(email: email, password: "Password1!", admin: admin)
    person = Person.create!(user: user, first_name: first, last_name: last)
    Membership.create!(person: person, team: @team)
    person
  end
end
