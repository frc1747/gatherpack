# Removes a relationship, as RelationshipsController#destroy does: Relationship.find, authorize
# destroy?, destroy. RelationshipPolicy#destroy? is admins and, by the type's guardianship: for a
# minor one, managers of the child other than the child; for a consented one, the two people in it
# and managers of either; otherwise only the two people in it. "Managers" is the policies'
# manages?, under which nobody manages an admin, an architect or a leader higher up. The profile
# in the URL decides nothing.
#
# Someone destroy? refuses gets "Not allowed" if the relationship is in
# policy_scope(Relationship) and "Not found" otherwise. destroy? is asked first because it may
# allow someone that scope leaves out.
class Mcp::Tools::RemoveRelationship < Mcp::Tool
  include Mcp::RelationshipRecords

  tool_name "remove_relationship"
  description "Remove a relationship, as Delete does on a person's Relationships page. One you can see but not remove is \"Not allowed\". Returns what was removed."
  scope :write
  destructive
  input_schema(
    properties: { relationship_id: { type: "string", description: "The relationship's ID (rel_)" } },
    required: %w[relationship_id]
  )
  output_schema(Mcp::RelationshipRecords::SCHEMA.merge(
    properties: Mcp::RelationshipRecords::SCHEMA[:properties].merge(removed: { type: "boolean" }),
    required: Mcp::RelationshipRecords::SCHEMA[:required] + %w[removed]
  ))

  def call(relationship_id:)
    relationship = ctx.find(Relationship.all, relationship_id)
    not_found! unless ctx.allowed?(relationship, :destroy?) || ctx.policy_scope(Relationship).exists?(id: relationship.id)
    ctx.authorize!(relationship, :destroy?)
    invalid_argument!(relationship.errors.full_messages.to_sentence) unless relationship.destroy

    changed!(relationship)
    relationship_json(relationship).merge(removed: true)
  end
end
