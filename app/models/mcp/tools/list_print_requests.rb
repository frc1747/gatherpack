# The 3D print requests the viewer can see, as 3D print requests lists them
# (PrintQueue::RequestsController#index: authorize index?, policy_scope(PrintRequest), newest
# first, open ones in queue order). mine is My requests (their own and those they follow).
# waiting_for_someone is what To print lists under Waiting for someone (PrintRequest.to_take),
# among the requests the viewer sees. Needs the print queue feature.
class Mcp::Tools::ListPrintRequests < Mcp::Tool
  include Mcp::PrintRecords

  tool_name "list_print_requests"
  description "3D print requests you can see, newest first, with status, requester, needed-by and how many are still to print. " \
    "Filters: status, mine (your own and those you follow), waiting_for_someone (has something the print team can take). " \
    "Open and waiting requests come in queue order: do first, then soonest needed."
  scope :read
  feature :print_queue
  input_schema(
    properties: {
      status: { type: "string", enum: PrintRequest.statuses.keys, description: "Only requests in this status" },
      mine: { type: "boolean", description: "Only your own requests and those you follow (default false)" },
      waiting_for_someone: { type: "boolean", description: "Only requests with something left to take (default false)" },
      limit: limit_property
    }
  )
  output_schema(
    type: "object",
    properties: { items: { type: "array", items: Mcp::PrintRecords::REQUEST_SCHEMA }, truncated: { type: "boolean" } },
    required: %w[items truncated]
  )

  def call(status: nil, mine: false, waiting_for_someone: false, limit: DEFAULT_LIMIT)
    ctx.authorize!(PrintRequest, :index?)
    requests = ctx.policy_scope(PrintRequest).includes(:requested_by, print_parts: :print_jobs)
    requests = requests.where(status: status) if status
    if mine
      requests = requests.where(requested_by: ctx.person)
        .or(requests.where(id: PrintRequestFollower.where(person: ctx.person).select(:print_request_id)))
    end
    requests = requests.where(id: PrintRequest.to_take.reorder(nil).select(:id)) if waiting_for_someone
    requests = waiting_for_someone || status == "open" ? requests.in_queue_order : requests.order(number: :desc)
    list(requests, limit: limit) { |print_request| print_request_json(print_request) }
  end
end
