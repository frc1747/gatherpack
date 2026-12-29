# Adds a comment to a 3D print request's timeline, as the box under it does
# (PrintQueue::RequestsController#comment).
#
# Mirrors: the request is found in policy_scope(PrintRequest) and asked show?, then
# PrintQueue::Actions.comment: anyone who sees a sent request, whatever its state, but not a
# draft. The comment stays out of the Rails log. Needs the print queue feature.
class Mcp::Tools::CommentOnPrintRequest < Mcp::Tool
  include Mcp::PrintRecords

  tool_name "comment_on_print_request"
  description "Comment on a 3D print request, on its timeline. Everyone who can see the request can read it, and the requester, " \
    "followers and whoever is printing it may be told. It can't be edited or deleted. Returns the request."
  scope :write
  feature :print_queue
  input_schema(
    properties: {
      print_request_id: { type: "string", description: "The request's ID (prq_)" },
      comment: { type: "string", description: "What to say, up to 5,000 characters" }
    },
    required: %w[print_request_id comment],
    closed: true
  )
  output_schema(Mcp::PrintRecords::REQUEST_SCHEMA)

  def call(print_request_id:, comment:)
    print_request = find_print_request(print_request_id)
    event = print_action { PrintQueue::Actions.comment(print_request, by: ctx.person, comment: comment) }
    changed!(print_request.reload, event)
    print_request_json(print_request)
  end
end
