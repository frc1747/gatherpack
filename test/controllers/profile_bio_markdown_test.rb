require "test_helper"

class ProfileBioMarkdownTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    host! "localhost"

    @admin = create_user("admin@example.com", admin: true)
    @member = create_user("member@example.com")
  end

  test "a javascript: link in a bio isn't a live link on the profile page" do
    sign_in @member
    patch person_path(@member.person), params: { person: { bio: "**About me** [x](JaVaScRiPt:alert(1))" } }
    assert_equal "**About me** [x](JaVaScRiPt:alert(1))", @member.person.reload.bio

    sign_in @admin
    get person_path(@member.person)

    assert_response :success
    assert_select "strong", text: "About me"
    assert_select "a", text: "x", count: 1
    assert_select "a[href]", text: "x", count: 0
    links = css_select("[href]").map { |element| element["href"].strip }
    assert_empty links.grep(/\Ajavascript:/i)
  end

  private

  def create_user(email, **flags)
    user = User.create!(email: email, password: "Password1!", **flags)
    Person.create!(user: user, first_name: "Test", last_name: "Person")
    user
  end
end
