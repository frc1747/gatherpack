# Makes a 3D print request, as New request does (PrintQueue::RequestsController#create, the
# form's parts and Send request), through PrintQueue::Actions: start_draft and add_part, then
# submit when asked to.
#
# A file can't be added here, so a part has a link or waits for its file. While one does the
# request stays a draft, whatever submit says, and the answer names those parts and gives the
# page to add them on. With a link on every part, submit: true sends it. Everything is one step:
# a refusal (who can ask, a bad link, nothing to say what it's for) leaves nothing behind.
# Material, color and strength are rows of the group's lists, by ID or name. Needs the print
# queue feature.
class Mcp::Tools::CreatePrintRequest < Mcp::Tool
  include Mcp::PrintRecords

  PART_PROPERTIES = {
    name: { type: "string", description: "What the part is, like \"Camera bracket\"" },
    quantity: { type: "integer", minimum: 1, maximum: PrintPart::MAX_QUANTITY, description: "How many (default 1)" },
    link: { type: "string", description: "Where the design is kept online (https). It only works if it opens without the person's account. " \
      "Leave out when they have a file: they add it on the page." },
    material: { type: "string", description: "A material's name, like \"PETG\". Leave out if not sure." },
    color: { type: "string", description: "A color's name. Leave out for any." },
    strength: { type: "string", description: "How strong, by name, like \"Normal\" or \"Strong\". Leave out if not sure." },
    units: { type: "string", enum: PrintPart::UNITS.keys, description: "The file's units (default mm)" },
    orientation: { type: "string", description: "Which way up to print it. Leave out for whatever prints best." },
    supports: { type: "string", enum: PrintPart::SUPPORTS.keys, description: "Leave out for whatever prints best" },
    layer_height: { type: "number", minimum: 0.01, maximum: 5, description: "In mm. Only if they know; the strength suggests one." },
    walls: { type: "integer", minimum: 1, maximum: 100 },
    infill_percent: { type: "integer", minimum: 0, maximum: 100 },
    must_fit: { type: "string", description: "Holes or edges that must fit exactly" },
    finishing: { type: "string", description: "Like \"Press in the brass inserts\"" },
    note: { type: "string" }
  }.freeze
  LISTS = { "material" => PrintMaterial, "color" => PrintColor, "strength" => PrintStrength }.freeze

  tool_name "create_print_request"
  description "Ask for parts to be 3D printed: makes a request with one or more parts, as New request does. Files can't be " \
    "uploaded here: a part without a link needs its file added on the request's page, so the request stays a draft; give the " \
    "person its url and say which parts need files (needs_files). With a link on every part, submit: true sends it to the print " \
    "team, once the person has agreed to send it. Everyone who can ask for 3D prints can see a sent request. Returns the request."
  scope :write
  feature :print_queue
  input_schema(
    properties: {
      parts: {
        type: "array", minItems: 1, maxItems: PrintRequest::MAX_PARTS,
        items: { type: "object", properties: PART_PROPERTIES, required: %w[name], additionalProperties: false }
      },
      purpose: { type: "string", description: "What it's for, in a line; required to send. The most useful thing for the person printing: \"Holds the camera on the robot; takes hits\"" },
      title: { type: "string", description: "A name for the request (default the first part's)" },
      needed_by: { type: "string", format: "date", description: "Due by (YYYY-MM-DD), today or later; required to send. Ask the person for it, don't make one up." },
      asap: { type: "boolean", description: "Flag it ASAP (default false); needed_by is required either way" },
      submit: { type: "boolean", description: "Send it to the print team if no part needs a file (default false: keep a draft)" }
    },
    required: %w[parts],
    closed: true
  )
  output_schema(
    type: "object",
    properties: { print_request: Mcp::PrintRecords::REQUEST_SCHEMA, sent: { type: "boolean" }, needs_files: { type: "array", items: { type: "string" } } },
    required: %w[print_request sent needs_files]
  )

  def call(parts:, purpose: nil, title: nil, needed_by: nil, asap: false, submit: false)
    attributes = { "title" => title, "purpose" => purpose, "needed_by" => needed_by_date(needed_by), "asap" => asap }.compact
    print_request = print_action do
      PrintRequest.transaction do
        draft = PrintQueue::Actions.start_draft(by: ctx.person, attributes: attributes)
        parts.each { |part| PrintQueue::Actions.add_part(draft, part_attributes(part), by: ctx.person) }
        draft.reload
        PrintQueue::Actions.submit(draft, by: ctx.person) if submit && draft.print_parts.all?(&:design?)
        draft
      end
    end
    changed!(print_request.reload, *print_request.print_parts)
    { print_request: print_request_json(print_request), sent: !print_request.draft?, needs_files: print_request.print_parts.reject(&:design?).map(&:name) }
  end

  private

  def needed_by_date(value)
    return if value.blank?
    raise Date::Error unless value.match?(/\A\d{4}-\d{2}-\d{2}\z/)

    Date.iso8601(value)
  rescue Date::Error
    invalid_argument!("needed_by must be a date, YYYY-MM-DD")
  end

  # One part's arguments as PrintPart::EDITABLE_FIELDS.
  def part_attributes(part)
    rows = LISTS.to_h { |name, model| [ "print_#{name}_id", print_list_row(model, part[name], name)&.id ] }
    part.except("link", *LISTS.keys).merge("url" => part["link"]).merge(rows).compact
  end
end
