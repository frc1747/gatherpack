# Takes parts of a 3D print request to print, as Take does (PrintQueue::PrintsController#create).
#
# Mirrors: the request is found in policy_scope(PrintRequest), a printer in
# policy_scope(Printer), and PrintQueue::Actions.take does the rest under the request's lock:
# only the print team, only while the request is open, never more than is left, on one of their
# own printers or one of the group's that's taking prints. Its refusals ("Someone just took
# this") come back with the page's message. Without parts it takes everything left, which is what
# Take opens to. Needs the print queue feature.
class Mcp::Tools::TakePrintRequest < Mcp::Tool
  include Mcp::PrintRecords

  tool_name "take_print_request"
  description "Take a 3D print request to print, for people on the print team: everything still to print, or some of it with " \
    "parts. Say when it will be ready (expected_on), which the requester sees. Makes one print for each part, to move on with " \
    "update_print. Returns the prints and the request."
  scope :write
  feature :print_queue
  input_schema(
    properties: {
      print_request_id: { type: "string", description: "The request's ID (prq_)" },
      expected_on: { type: "string", format: "date", description: "When it will be ready (YYYY-MM-DD), today or later" },
      parts: {
        type: "array", minItems: 1, maxItems: PrintRequest::MAX_PARTS,
        description: "Take only these. Default: everything still to print.",
        items: {
          type: "object",
          properties: {
            part_id: { type: "string", description: "The part's ID (prp_)" },
            quantity: { type: "integer", minimum: 1, maximum: PrintPart::MAX_QUANTITY, description: "How many of it to take" }
          },
          required: %w[part_id quantity],
          additionalProperties: false
        }
      },
      printer_id: { type: "string", description: "Which printer (prtr_), from list_printers. Leave out if not sure yet." }
    },
    required: %w[print_request_id expected_on],
    closed: true
  )
  output_schema(
    type: "object",
    properties: { prints: { type: "array", items: Mcp::PrintRecords::PRINT_SCHEMA }, print_request: Mcp::PrintRecords::REQUEST_SCHEMA },
    required: %w[prints print_request]
  )

  def call(print_request_id:, expected_on:, parts: nil, printer_id: nil)
    print_request = find_print_request(print_request_id)
    printer = ctx.find(Printer, printer_id) if printer_id
    prints = print_action do
      PrintQueue::Actions.take(print_request, by: ctx.person, expected_on: expected_on, parts: parts && quantities(parts), printer: printer)
    end
    changed!(*prints, print_request)
    { prints: prints.map { |print| print_json(print) }, print_request: print_request_json(print_request.reload) }
  end

  private

  def quantities(parts)
    wanted = parts.to_h { |part| part.values_at("part_id", "quantity") }
    invalid_argument!("List each part once") if wanted.size < parts.size
    wanted
  end
end
