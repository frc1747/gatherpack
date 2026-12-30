# What the 3D print queue tools share: a request, a part, a file and a print as the pages show
# them to the viewer, and the lookups those pages make.
#
# Requests are found through policy_scope(PrintRequest) and asked show?, and prints through
# policy_scope(PrintJob). As on the pages, printers and the numbers behind a strength show only
# to the print team and its managers. A file is its name and size: never its contents, and never
# a link to it. Files are opened, and added, on the request's page (url).
#
# Every change goes through PrintQueue::Actions, which checks who may make it; its
# PrintQueue::Refused comes back as an invalid-argument error with the page's message.
module Mcp::PrintRecords
  NULLABLE_STRING = { type: %w[string null] }.freeze
  NULLABLE_REF = { anyOf: [ Mcp::Tool::REF_SCHEMA, { type: "null" } ] }.freeze

  REQUEST_REF_PROPERTIES = {
    id: { type: "string" },
    number: { type: "integer" },
    title: { type: "string" },
    url: { type: "string" }
  }.freeze
  REQUEST_REF_SCHEMA = { type: "object", properties: REQUEST_REF_PROPERTIES, required: %w[id number title url] }.freeze

  # A request as the request list shows it.
  REQUEST_SCHEMA = {
    type: "object",
    properties: REQUEST_REF_PROPERTIES.merge(
      status: { type: "string", enum: PrintRequest.statuses.keys },
      status_text: { type: "string" },
      requested_by: Mcp::Tool::REF_SCHEMA,
      needed_by: NULLABLE_STRING,
      asap: { type: "boolean" },
      do_first: { type: "boolean" },
      part_count: { type: "integer" },
      still_to_print: { type: "integer" },
      updated_at: { type: "string" }
    ),
    required: REQUEST_REF_SCHEMA[:required] + %w[status status_text requested_by needed_by asap do_first part_count still_to_print updated_at]
  }.freeze

  # A print: some number of one part, with whoever has it.
  PRINT_SCHEMA = {
    type: "object",
    properties: {
      id: { type: "string" },
      part: { type: "string" },
      quantity: { type: "integer" },
      status: { type: "string", enum: PrintJob.statuses.keys },
      person: Mcp::Tool::REF_SCHEMA,
      mine: { type: "boolean" },
      expected_on: NULLABLE_STRING,
      late: { type: "boolean" },
      printer: NULLABLE_REF,
      pickup_place: NULLABLE_STRING,
      from_old_version: { type: "boolean" },
      material: NULLABLE_STRING,
      color: NULLABLE_STRING,
      note: NULLABLE_STRING
    },
    required: %w[id part quantity status person mine expected_on late printer pickup_place from_old_version material color note]
  }.freeze

  private

  # The request with this ID the viewer may see, as the request page finds it.
  def find_print_request(id, scope: ctx.policy_scope(PrintRequest))
    print_request = ctx.find(scope, id)
    ctx.authorize!(print_request, :show?)
    print_request
  end

  # Runs a domain action, giving back its refusal as the page's message.
  def print_action
    yield
  rescue PrintQueue::Refused => e
    invalid_argument!(e.message)
  end

  # An active row of a managed list from an ID or name (case ignored), or an invalid-argument
  # error listing the active names. nil when none was given.
  def print_list_row(model, value, what)
    text = value.to_s.strip
    return if text.empty?

    rows = model.active.ordered
    Mcp.find_by_neat_id(rows, text) || rows.find { |row| row.name.casecmp?(text) } ||
      invalid_argument!("#{what} must be one of: #{rows.map(&:name).join(", ")}")
  end

  # Whether the viewer sees printers and the numbers behind a strength.
  def print_team?
    ctx.allowed?(Printer, :index?)
  end

  # Of a request or a part of it. Nobody prints the rest of a request that's over, and its page
  # leaves the count out.
  def still_to_print(record)
    print_request = record.is_a?(PrintPart) ? record.print_request : record
    print_request.finished? ? 0 : record.still_to_print
  end

  # A draft's page is its form.
  def print_request_url(print_request)
    routes = Rails.application.routes.url_helpers
    print_request.draft? ? routes.edit_print_queue_request_url(print_request) : routes.print_queue_request_url(print_request)
  end

  def print_request_ref_json(print_request)
    { id: print_request.neat_id, number: print_request.number, title: print_request.display_title, url: print_request_url(print_request) }
  end

  def print_request_json(print_request)
    print_request_ref_json(print_request).merge(
      status: print_request.status,
      status_text: print_request.state_words,
      requested_by: person_json(print_request.requested_by),
      needed_by: date_json(print_request.needed_by),
      asap: print_request.asap?,
      do_first: print_request.do_first?,
      part_count: print_request.print_parts.size,
      still_to_print: still_to_print(print_request),
      updated_at: time_json(print_request.updated_at)
    )
  end

  # With what the pages say about a print: its date while someone has it, its place once it's
  # there, and why when it was rejected.
  def print_json(print)
    mine = print.person_id == ctx.person&.id
    {
      id: print.neat_id,
      part: print.print_part.name,
      quantity: print.quantity,
      status: print.status,
      person: person_json(mine ? ctx.person : print.person),
      mine: mine,
      expected_on: (date_json(print.expected_on) if print.in_hand?),
      late: print.overdue?,
      printer: (printer_ref_json(print.printer) if print.printer && print_team?),
      pickup_place: (print.pickup_place&.name if print.ready? || print.collected?),
      from_old_version: print.live? && print.from_old_version?,
      # What it's printed in, once started; the part has what was asked for.
      material: (print.material_used&.name unless print.taken?),
      color: (print.color_used&.name unless print.taken?),
      note: (print.note.presence if print.rejected?)
    }
  end

  def printer_ref_json(printer)
    { id: printer.neat_id, name: printer.name }
  end
end
