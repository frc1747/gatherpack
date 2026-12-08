# A sheet's on_behalf_of_mode now follows its "sign up others" relationship
# types: a sheet set to related people (1) with no types ticked allowed no one
# but the person taking the place, so it becomes nobody else (0).
#
# down changes nothing: afterwards these sheets can't be told apart from
# sheets that were nobody else all along, and both allow the same.
class FamilySignupsFollowRelationshipTypes < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      UPDATE signup_sheets SET on_behalf_of_mode = 0
      WHERE on_behalf_of_mode = 1 AND cardinality(others_relationship_type_ids) = 0
    SQL
  end

  def down
  end
end
