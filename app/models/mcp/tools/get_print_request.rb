# One 3D print request as its page shows it to the viewer (PrintQueue::RequestsController#show):
# its parts with their files, settings and prints, who follows it, and the timeline.
#
# Mirrors: set_print_request (policy_scope(PrintRequest), authorize show?), so a draft is its
# requester's alone. As the page: prints that were given back aren't listed; printers and the
# numbers behind a strength show only to the print team and its managers; the timeline leaves out
# the filament used and whose it was, following, names the prints an entry moved but
# not those a change only affects, and gives a part only for a change to that part. A file is its
# name and size, never its contents or a link to it: url is the page to download it from.
# Needs the print queue feature.
class Mcp::Tools::GetPrintRequest < Mcp::Tool
  include Mcp::PrintRecords

  FILE_SCHEMA = {
    type: "object",
    properties: {
      filename: { type: "string" },
      kind: { type: "string", enum: PrintFile.kinds.keys },
      version: { type: "integer" },
      bytes: { type: %w[integer null] },
      old: { type: "boolean" },
      kept: { type: "boolean" }
    },
    required: %w[filename kind version bytes old kept]
  }.freeze

  NUMBERS_SCHEMA = {
    type: "object",
    properties: { layer_height_mm: { type: %w[number null] }, walls: { type: %w[integer null] }, infill_percent: { type: %w[integer null] } },
    required: %w[layer_height_mm walls infill_percent]
  }.freeze

  PART_SCHEMA = {
    type: "object",
    properties: {
      id: { type: "string" },
      name: { type: "string" },
      quantity: { type: "integer" },
      still_to_print: { type: "integer" },
      can_be_taken: { type: "integer" },
      waiting_for_new_file: { type: "boolean" },
      needs_file: { type: "boolean" },
      link: Mcp::PrintRecords::NULLABLE_STRING,
      files: { type: "array", items: FILE_SCHEMA },
      material: Mcp::PrintRecords::NULLABLE_STRING,
      color: Mcp::PrintRecords::NULLABLE_STRING,
      strength: Mcp::PrintRecords::NULLABLE_STRING,
      asked_for: NUMBERS_SCHEMA,
      print_with: { anyOf: [ NUMBERS_SCHEMA, { type: "null" } ] },
      units: { type: "string", enum: PrintPart::UNITS.keys },
      orientation: Mcp::PrintRecords::NULLABLE_STRING,
      supports: Mcp::PrintRecords::NULLABLE_STRING,
      must_fit: Mcp::PrintRecords::NULLABLE_STRING,
      finishing: Mcp::PrintRecords::NULLABLE_STRING,
      note: Mcp::PrintRecords::NULLABLE_STRING,
      prints: { type: "array", items: Mcp::PrintRecords::PRINT_SCHEMA }
    },
    required: %w[id name quantity still_to_print can_be_taken waiting_for_new_file needs_file link files material color strength asked_for
      print_with units orientation supports must_fit finishing note prints]
  }.freeze

  VALUE_SCHEMA = { type: %w[string number boolean null] }.freeze
  EVENT_SCHEMA = {
    type: "object",
    properties: {
      action: { type: "string" },
      by: { type: "string" },
      at: { type: "string" },
      part: Mcp::PrintRecords::NULLABLE_STRING,
      prints: { type: "array", items: { type: "string" } },
      changes: {
        type: "array",
        items: { type: "object", properties: { field: { type: "string" }, before: VALUE_SCHEMA, after: VALUE_SCHEMA }, required: %w[field before after] }
      },
      comment: Mcp::PrintRecords::NULLABLE_STRING
    },
    required: %w[action by at part prints changes comment]
  }.freeze

  # Following shows in its own list, not the timeline.
  HIDDEN_ACTIONS = %w[followed unfollowed].freeze
  # Entries whose prints are those the change affects, not ones it moved.
  AFFECTING_ACTIONS = %w[edited file_added file_replaced file_removed cancelled declined].freeze
  # What a printed entry keeps for the filament report; the page shows them to nobody.
  FILAMENT_FIELDS = %w[grams filament_owner material_id material color].freeze

  tool_name "get_print_request"
  description "One 3D print request as its page shows it to you: what it's for, each part with its files (names and sizes), link, " \
    "how to print it and who has which prints, the followers and the timeline. Blank settings leave the choice to whoever " \
    "prints it. Files are opened and added on its page (url), not here."
  scope :read
  feature :print_queue
  input_schema(
    properties: { print_request_id: { type: "string", description: "The request's ID (prq_)" } },
    required: %w[print_request_id]
  )
  output_schema(
    type: "object",
    properties: Mcp::PrintRecords::REQUEST_SCHEMA[:properties].merge(
      purpose: Mcp::PrintRecords::NULLABLE_STRING,
      files_cleared_on: Mcp::PrintRecords::NULLABLE_STRING,
      parts: { type: "array", items: PART_SCHEMA },
      followers: { type: "array", items: Mcp::Tool::REF_SCHEMA },
      timeline: { type: "array", items: EVENT_SCHEMA }
    ),
    required: Mcp::PrintRecords::REQUEST_SCHEMA[:required] + %w[purpose files_cleared_on parts followers timeline]
  )

  def call(print_request_id:)
    print_request = find_print_request(print_request_id, scope: with_details)
    print_request_json(print_request).merge(
      purpose: print_request.purpose.presence,
      files_cleared_on: date_json(print_request.files_cleared_at),
      parts: print_request.print_parts.map { |part| part_json(part) },
      followers: print_request.print_request_followers.map(&:person).sort_by { |person| person.identifier_name.to_s }
        .map { |person| person_json(person) },
      timeline: print_request.events.includes(:actor, :print_part).reject { |event| event.action.in?(HIDDEN_ACTIONS) }
        .map { |event| event_json(event) }
    )
  end

  private

  def with_details
    ctx.policy_scope(PrintRequest).includes(:requested_by, print_request_followers: :person,
      print_parts: [ :print_material, :print_color, :print_strength, { print_files: { file_attachment: :blob } },
        { print_jobs: %i[person printer pickup_place print_file print_material print_color] } ])
  end

  def part_json(part)
    {
      id: part.neat_id,
      name: part.name,
      quantity: part.quantity,
      still_to_print: still_to_print(part),
      can_be_taken: part.print_request.open? ? part.to_take : 0,
      waiting_for_new_file: part.waiting_for_file? && still_to_print(part).positive?,
      needs_file: still_to_print(part).positive? && !part.design?,
      link: part.url.presence,
      files: part.print_files.map { |file| file_json(file) },
      material: part.print_material&.name,
      color: part.print_color&.name,
      strength: part.print_strength&.name,
      asked_for: numbers_json(part),
      print_with: (numbers_json(part.settings) if print_team?),
      units: part.units || "mm",
      orientation: part.orientation.presence,
      supports: part.supports,
      must_fit: part.must_fit.presence,
      finishing: part.finishing.presence,
      note: part.note.presence,
      prints: part.print_jobs.reject(&:given_back?).map { |print| print_json(print) }
    }
  end

  def file_json(file)
    { filename: file.filename, kind: file.kind, version: file.version, bytes: file.byte_size, old: file.old?, kept: file.stored? }
  end

  # From a part's own columns, or its settings with the strength's filled in.
  def numbers_json(source)
    { layer_height_mm: source[:layer_height]&.to_f, walls: source[:walls], infill_percent: source[:infill_percent] }
  end

  def event_json(event)
    prints = event.action.in?(AFFECTING_ACTIONS) ? [] : Array(event.field_changes["prints"])
    {
      action: event.action,
      by: event.actor&.identifier_name || "GatherPack",
      at: time_json(event.created_at),
      part: (event.print_part&.name unless whole_request?(event)),
      prints: prints.map { |print| "#{print["quantity"]} × #{print["part"]}" },
      changes: event.field_changes.except("prints", "status", *FILAMENT_FIELDS).map do |field, value|
        value = [ nil, value.join(", ") ] if field == "printed_in"
        before, after = value.is_a?(Array) ? value : [ nil, value ]
        { field: field, before: before, after: after }
      end,
      comment: event.comment.presence
    }
  end

  # A change to the request itself. Its entry still has a part when it affects a single print.
  def whole_request?(event)
    event.action.in?(%w[cancelled declined]) ||
      (event.action == "edited" && event.field_changes.keys.intersect?(PrintRequest::EDITABLE_FIELDS))
  end
end
