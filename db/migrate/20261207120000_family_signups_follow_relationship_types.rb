# A sheet's on_behalf_of_mode now follows its "sign up others" relationship
# types, so each sheet is stored as what it already allowed:
#
# - related people (1) with no types ticked allowed no one but the person
#   taking the place, so it becomes nobody else (0);
# - nobody else (0) with types ticked already let people sign up their
#   family, so it becomes related people (1).
#
# Anyone (2) is left alone. down changes nothing: afterwards these sheets
# can't be told apart from sheets stored that way all along.
class FamilySignupsFollowRelationshipTypes < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      UPDATE signup_sheets
      SET on_behalf_of_mode = CASE WHEN cardinality(others_relationship_type_ids) = 0 THEN 0 ELSE 1 END
      WHERE on_behalf_of_mode IN (0, 1)
    SQL
  end

  def down
  end
end
