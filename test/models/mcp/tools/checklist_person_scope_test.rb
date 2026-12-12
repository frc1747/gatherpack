require "test_helper"
require_relative "../../../support/mcp_checklists_world"

# A person ID the caller can't see answers as a made-up one does, in every checklist and intake
# tool that takes one. Strangers here are outside the caller's policy_scope(Person): to
# alpha_member, someone in Beta (whom Eligibility doesn't cover); to kid_parent and grant_holder,
# who are on no team but see Eligibility, someone it does cover.
class Mcp::Tools::ChecklistPersonScopeTest < ActiveSupport::TestCase
  include McpChecklistsWorld

  setup do
    build_mcp_world
    build_mcp_checklists_world
  end

  # Asserts the tool gives viewer the same answer, this error and no record, for the stranger,
  # a well-formed ID nobody has and a malformed one.
  def assert_same_for_stranger_and_fake(error, name, viewer, stranger, **arguments)
    assert_not mcp_context(user(viewer)).policy_scope(Person).exists?(id: person(stranger).id), "#{viewer} can see #{stranger}"

    ids = [ person(stranger).neat_id, Person.new(id: SecureRandom.uuid).neat_id, "per_nope" ]
    answers = ids.map do |id|
      result = nil
      assert_no_difference([ -> { ChecklistAttestation.count }, -> { ChecklistExcuse.count }, -> { CommitmentAdjustment.count } ]) do
        result = call_tool(name, user: user(viewer), **arguments, person_id: id)
      end
      [ result.error, result.value, result.changed ]
    end
    assert_equal [ [ error, answers.first[1], nil ] ] * ids.size, answers, "#{name} as #{viewer} for #{stranger}"
  end

  # Each plain member, with a person they can't see.
  PAIRS = [ %i[alpha_member beta_member], %i[kid_parent alpha_member], %i[beta_member alpha_member] ].freeze

  test "checklist_status on one checklist" do
    PAIRS.each do |viewer, stranger|
      assert_same_for_stranger_and_fake("Not found", "checklist_status", viewer, stranger, checklist_id: @checklist.neat_id)
    end
  end

  test "checklist_status on every checklist" do
    (PAIRS + [ %i[grant_holder alpha_member] ]).each do |viewer, stranger|
      assert_same_for_stranger_and_fake("Not found", "checklist_status", viewer, stranger)
    end
  end

  test "add_credit_adjustment" do
    arguments = { checklist_id: @checklist.neat_id, item_id: @shifts.neat_id, credits: 1, reason: "Ran the raffle" }

    assert_same_for_stranger_and_fake("Not allowed", "add_credit_adjustment", :alpha_member, :beta_member, **arguments)
    assert_same_for_stranger_and_fake("Not allowed", "add_credit_adjustment", :kid_parent, :alpha_member, **arguments)
    assert_same_for_stranger_and_fake("Not found", "add_credit_adjustment", :beta_member, :alpha_member, **arguments)
  end

  test "add_credit_adjustment past the permission check, as an organizer" do
    assert_same_for_stranger_and_fake("Not found", "add_credit_adjustment", :organizer, :beta_member,
      checklist_id: @checklist.neat_id, item_id: @shifts.neat_id, credits: 1, reason: "Ran the raffle")
  end

  test "add_credit_adjustment still works for a manager adjusting someone they manage" do
    result = call_tool("add_credit_adjustment", user: user(:alpha_manager), checklist_id: @checklist.neat_id, item_id: @shifts.neat_id,
      person_id: person(:alpha_member).neat_id, credits: 1, reason: "Ran the raffle")

    assert_nil result.error
    assert_equal [ person(:alpha_member), person(:alpha_manager) ], [ CommitmentAdjustment.sole.person, CommitmentAdjustment.sole.created_by ]
  end

  test "attest_item" do
    arguments = { checklist_id: @checklist.neat_id, item_id: @handbook.neat_id }

    assert_same_for_stranger_and_fake("Not found", "attest_item", :alpha_member, :beta_member, **arguments)
    assert_same_for_stranger_and_fake("Not found", "attest_item", :kid_parent, :alpha_member, **arguments)
    assert_same_for_stranger_and_fake("Not found", "attest_item", :grant_holder, :alpha_member, **arguments)
    assert_same_for_stranger_and_fake("Not found", "attest_item", :beta_member, :alpha_member, **arguments)
  end

  test "excuse_item" do
    arguments = { checklist_id: @checklist.neat_id, item_id: @login.neat_id, reason: "Ill" }

    assert_same_for_stranger_and_fake("Not allowed", "excuse_item", :alpha_member, :beta_member, **arguments)
    assert_same_for_stranger_and_fake("Not allowed", "excuse_item", :kid_parent, :alpha_member, **arguments)
    assert_same_for_stranger_and_fake("Not found", "excuse_item", :beta_member, :alpha_member, **arguments)
  end

  test "excuse_item past the permission check, as the checklist's manager" do
    assert_same_for_stranger_and_fake("Not found", "excuse_item", :alpha_manager, :beta_member,
      checklist_id: @checklist.neat_id, item_id: @login.neat_id, reason: "Ill")
  end
end
