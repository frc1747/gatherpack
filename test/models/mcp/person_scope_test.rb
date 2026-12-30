require "test_helper"
require_relative "../../support/mcp_world"
require_relative "../../support/mcp_scope_assertions"

# Every core tool that takes a person's ID, called with someone the caller can't
# see and with a made-up ID: the two answers must be the same.
class Mcp::PersonScopeTest < ActiveSupport::TestCase
  include McpWorld
  include McpScopeAssertions

  MARCH = { from: "2026-03-01", to: "2026-03-31" }.freeze

  setup do
    build_mcp_world
    build_mcp_time_world
  end

  # Tool name and the other arguments it needs. The team, event and period are
  # ones the caller can see; each run also checks that with the caller's own ID
  # (visible:), so a refusal is about the person and not the other arguments.
  def person_tools(team: @alpha, event: @alpha_event, period: @alpha_period)
    {
      "add_login" => { email: "newlogin@example.com" },
      "add_team_member" => { team_id: team.neat_id },
      "add_token" => { value: "170000000034" },
      "assign_badge" => { badge_id: @access_badge.neat_id },
      "clock_out" => {},
      "get_person" => {},
      "list_calendar_notes" => MARCH,
      "list_checkins" => MARCH,
      "list_punches" => MARCH,
      "list_tokens" => {},
      "record_checkin" => { event_id: event.neat_id },
      "record_punch" => { starts_at: "2026-03-11T08:00:00Z", period_id: period.neat_id },
      "time_clock_hours" => MARCH,
      "update_person" => { bio: "Changed" }
    }
  end

  # The time clock write tools refuse anyone who may not enter punches before
  # they look at the person, so a plain member gets that refusal for both.
  PLAIN_MEMBER_REFUSALS = { "clock_out" => "Not allowed", "record_punch" => "Not allowed" }.freeze

  test "a plain member gets the same answer for a stranger as for a made-up ID" do
    person_tools.each do |tool, arguments|
      assert_hidden_like_unknown(tool, user: user(:alpha_member), hidden: person(:beta_member), visible: person(:alpha_member),
        error: PLAIN_MEMBER_REFUSALS.fetch(tool, "Not found"), **arguments)
    end
  end

  test "a team manager gets the same answer for someone outside their teams as for a made-up ID" do
    person_tools.each do |tool, arguments|
      assert_hidden_like_unknown(tool, user: user(:alpha_manager), hidden: person(:beta_member), visible: person(:alpha_manager), **arguments)
    end
  end

  # The guardian joins a team of their own, so there's a team, event and period
  # they can see that the ward isn't on.
  test "a guardian on another team gets the same answer for their ward as for a made-up ID" do
    gamma = create_world_team("Gamma")
    Membership.create!(person: person(:guardian), team: gamma)
    tools = person_tools(team: gamma, event: create_world_event("Gamma Meeting", gamma, MCP_TIME_NOW), period: create_world_period("Gamma March", gamma))

    tools.each do |tool, arguments|
      assert_hidden_like_unknown(tool, user: user(:guardian), hidden: person(:ward), visible: person(:guardian),
        error: PLAIN_MEMBER_REFUSALS.fetch(tool, "Not found"), **arguments)
    end
  end

  test "update_punch moving a punch to someone out of sight" do
    @alpha_period.update!(permission: "added_by_manager")
    punch = TimeClockPunch.find_by!(person: person(:alpha_member))

    assert_hidden_like_unknown("update_punch", user: user(:alpha_manager), hidden: person(:beta_member), visible: person(:ward), punch_id: punch.neat_id)
  end

  # A plain member may not enter punches, so they're refused before the person is
  # looked up, on their own punch too, whatever the period allows.
  test "update_punch as a plain member, on their own punch" do
    @alpha_period.update!(permission: "added_by_user")
    punch = TimeClockPunch.find_by!(person: person(:alpha_member))

    assert_hidden_like_unknown("update_punch", user: user(:alpha_member), hidden: person(:beta_member), error: "Not allowed", punch_id: punch.neat_id)
  end

  test "add_relationship with a stranger on either side" do
    type = @parent_of.neat_id

    assert_hidden_like_unknown("add_relationship", user: user(:alpha_member), hidden: person(:beta_member), argument: :parent_id,
      child_id: person(:alpha_member).neat_id, relationship_type_id: type)
    assert_hidden_like_unknown("add_relationship", user: user(:alpha_member), hidden: person(:beta_member), argument: :child_id,
      parent_id: person(:alpha_member).neat_id, relationship_type_id: type)
  end

  # The fallback scope is the viewer's own relationships: a guardian reaches the
  # ward through it, and nobody else.
  test "add_relationship's fallback reaches only people related to the viewer" do
    type = @parent_of.neat_id

    assert_hidden_like_unknown("add_relationship", user: user(:guardian), hidden: person(:beta_member), argument: :child_id,
      parent_id: person(:guardian).neat_id, relationship_type_id: type)
    assert_hidden_like_unknown("add_relationship", user: user(:alpha_member), hidden: person(:guardian), argument: :parent_id,
      child_id: person(:alpha_member).neat_id, relationship_type_id: type)
  end
end
