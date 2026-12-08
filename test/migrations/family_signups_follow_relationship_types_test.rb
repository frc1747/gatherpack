require "test_helper"
require_relative "../support/signups_world"
require Rails.root.join("db/migrate/20261207120000_family_signups_follow_relationship_types")

# Runs the data migration inside the test's transaction. Sheets are set up
# with update_columns, as they were stored before the mode followed the
# relationship types.
class FamilySignupsFollowRelationshipTypesTest < ActiveSupport::TestCase
  include SignupsWorld

  setup do
    build_signups_world
    @untyped = create_world_sheet("Untyped")
    @untyped.update_columns(on_behalf_of_mode: SignupSheet.on_behalf_of_modes[:related_people], others_relationship_type_ids: [])
    @typed = create_world_sheet("Typed")
    @typed.update_columns(on_behalf_of_mode: SignupSheet.on_behalf_of_modes[:related_people], others_relationship_type_ids: [ @parent_of.id ])
    @ticked = create_world_sheet("Ticked")
    @ticked.update_columns(on_behalf_of_mode: SignupSheet.on_behalf_of_modes[:nobody_else], others_relationship_type_ids: [ @parent_of.id ])
    @plain = create_world_sheet("Plain")
    @plain.update_columns(on_behalf_of_mode: SignupSheet.on_behalf_of_modes[:nobody_else], others_relationship_type_ids: [])
    @anyone = create_world_sheet("Anyone")
    @anyone.update_columns(on_behalf_of_mode: SignupSheet.on_behalf_of_modes[:anyone], others_relationship_type_ids: [])
    @migration = FamilySignupsFollowRelationshipTypes.new
    @migration.verbose = false
  end

  test "related people with no types becomes nobody else" do
    @migration.migrate(:up)

    assert @untyped.reload.on_behalf_of_nobody_else?
    assert_empty @untyped.others_relationship_type_ids
  end

  test "nobody else with types ticked becomes related people, keeping its types" do
    @migration.migrate(:up)

    assert @ticked.reload.on_behalf_of_related_people?
    assert_equal [ @parent_of.id ], @ticked.others_relationship_type_ids
  end

  test "sheets already stored as what they allow, and anyone sheets, don't change" do
    @migration.migrate(:up)

    assert @typed.reload.on_behalf_of_related_people?
    assert_equal [ @parent_of.id ], @typed.others_relationship_type_ids
    assert @plain.reload.on_behalf_of_nobody_else?
    assert @anyone.reload.on_behalf_of_anyone?
  end

  test "down changes nothing, since migrated sheets can't be told apart" do
    @migration.migrate(:up)
    @migration.migrate(:down)

    assert @untyped.reload.on_behalf_of_nobody_else?
    assert @ticked.reload.on_behalf_of_related_people?
    assert @anyone.reload.on_behalf_of_anyone?
  end
end
