require "test_helper"
require_relative "../../../support/mcp_world"
require_relative "../../../support/mcp_scope_assertions"

# get_person against people/show: the bio and the relationships it returns are
# the ones the profile page renders for the same viewer.
class Mcp::Tools::GetPersonPageTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include McpWorld
  include McpScopeAssertions

  BIO = "Plays the tuba on weekends".freeze

  # The page renders each relationship as "<other person> [<label>]".
  RELATIONSHIP_BADGE = /([^<>\]]+?) \[(Parent of|Child of|Coach of|Coached by)\]/

  setup do
    host! "localhost"
    build_mcp_world
    person(:ward).update!(bio: BIO)
    coach = RelationshipType.create!(parent_label: "Coach of", child_label: "Coached by", permission: :added_by_admin)
    Relationship.create!(parent: person(:alpha_member), child: person(:ward), relationship_type: coach, created_by: person(:admin))
    Relationship.create!(parent: person(:beta_member), child: person(:ward), relationship_type: coach, created_by: person(:admin))
  end

  # What people/show renders for viewer: nil when it isn't found, else the bio
  # (if shown) and each relationship badge as "name [label]".
  def page_profile(viewer, subject)
    sign_in user(viewer)
    get person_path(person(subject))
    return nil if response.not_found?

    assert_response :success
    {
      bio: (BIO if response.body.include?(BIO)),
      relationships: response.body.scan(RELATIONSHIP_BADGE).map { |name, label| "#{name.strip} [#{label}]" }.sort
    }
  end

  # The same from get_person: nil when it's "Not found".
  def tool_profile(viewer, subject)
    result = call_tool("get_person", user: user(viewer), person_id: person(subject).neat_id)
    return nil if result.error == "Not found"

    assert_nil result.error
    {
      bio: result.value["bio"],
      relationships: result.value["relationships"].map { |item| "#{item["person"]["name"]} [#{item["label"]}]" }.sort
    }
  end

  def assert_matches_page(viewer, subject)
    page = page_profile(viewer, subject)
    tool = tool_profile(viewer, subject)
    page.nil? ? assert_nil(tool, "#{viewer} viewing #{subject}") : assert_equal(page, tool, "#{viewer} viewing #{subject}")
    page
  end

  test "a teammate gets the bio and only the relationships the page shows" do
    profile = assert_matches_page(:alpha_member, :ward)

    assert_equal BIO, profile[:bio]
    assert_equal [ "AlphaMember World [Coach of]" ], profile[:relationships]
  end

  test "a team manager gets what the page shows them, no wider" do
    profile = assert_matches_page(:alpha_manager, :ward)

    assert_equal BIO, profile[:bio]
    assert_equal [ "AlphaMember World [Coach of]" ], profile[:relationships]
  end

  test "a guardian in no team gets their own relationships, and the ward is not found on both" do
    assert_equal [ "Ward World [Child of]" ], assert_matches_page(:guardian, :guardian)[:relationships]
    assert_nil assert_matches_page(:guardian, :ward)
    assert_hidden_like_unknown("get_person", user: user(:guardian), hidden: person(:ward))
  end

  test "a guardian on the ward's team gets the ward's bio and the relationships the page shows" do
    Membership.create!(person: person(:guardian), team: @alpha)
    profile = assert_matches_page(:guardian, :ward)

    assert_equal BIO, profile[:bio]
    assert_equal [ "AlphaMember World [Coach of]", "Guardian World [Parent of]" ], profile[:relationships]
  end

  test "a member of another team can't find the ward, as the page can't" do
    assert_nil assert_matches_page(:beta_member, :alpha_member)
    assert_hidden_like_unknown("get_person", user: user(:beta_member), hidden: person(:alpha_member))
  end

  test "an admin gets every relationship, as the page shows" do
    assert_equal 3, assert_matches_page(:admin, :ward)[:relationships].size
  end
end
