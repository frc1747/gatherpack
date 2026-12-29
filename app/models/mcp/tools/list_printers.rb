# The 3D printers, as Printers lists them (PrintQueue::PrintersController#index: authorize
# index?, so the print team and its managers only; the group's first, then by name; retired ones
# on their own), with what's on each now. usable_by_me is what Take offers the viewer
# (Printer#usable_by?): for someone who prints, their own and the group's that are taking prints.
# Needs the print queue feature.
class Mcp::Tools::ListPrinters < Mcp::Tool
  include Mcp::PrintRecords

  tool_name "list_printers"
  description "The 3D printers, for the print team and its managers: whose each is (owner null: the group's), model, bed and " \
    "nozzles (size in mm, type, and which is the default), materials, whether it's taking prints, whether you can take prints on it, and what's printing on it now."
  scope :read
  feature :print_queue
  input_schema(
    properties: {
      retired: { type: "boolean", description: "The ones no longer in use instead (default false)" },
      limit: limit_property
    }
  )
  output_schema(
    type: "object",
    properties: {
      items: {
        type: "array",
        items: {
          type: "object",
          properties: {
            id: { type: "string" },
            name: { type: "string" },
            owner: Mcp::PrintRecords::NULLABLE_REF,
            model: Mcp::PrintRecords::NULLABLE_STRING,
            bed_width: { type: %w[number null] },
            bed_depth: { type: %w[number null] },
            bed_height: { type: %w[number null] },
            nozzles: {
              type: "array",
              items: {
                type: "object",
                properties: { size: { type: "number" }, type: { type: %w[string null] }, default: { type: "boolean" } },
                required: %w[size type default]
              }
            },
            materials: { type: "array", items: { type: "string" } },
            taking_prints: { type: "boolean" },
            usable_by_me: { type: "boolean" },
            note: Mcp::PrintRecords::NULLABLE_STRING,
            on_it_now: { type: "array", items: Mcp::PrintRecords::PRINT_SCHEMA }
          },
          required: %w[id name owner model bed_width bed_depth bed_height nozzles materials taking_prints usable_by_me note on_it_now]
        }
      },
      truncated: { type: "boolean" }
    },
    required: %w[items truncated]
  )

  def call(retired: false, limit: DEFAULT_LIMIT)
    ctx.authorize!(Printer, :index?)
    printers = ctx.policy_scope(Printer).where(active: !retired).includes(:owner, :print_materials, printer_nozzles: :print_nozzle_type)
      .order(Arel.sql("printers.owner_id IS NOT NULL"), Arel.sql("LOWER(printers.name)"), :id)
    current = ctx.policy_scope(PrintJob).printing.where(printer_id: printers.reorder(nil).select(:id))
      .includes(:person, :printer, :print_file, print_part: :print_files).order(:started_at).group_by(&:printer_id)
    prints = ctx.allowed?(PrintJob, :create?)
    list(printers, limit: limit) { |printer| printer_json(printer, current.fetch(printer.id, []), usable: prints && printer.usable_by?(ctx.person)) }
  end

  private

  def printer_json(printer, current, usable:)
    {
      id: printer.neat_id,
      name: printer.name,
      owner: printer.owner && person_json(printer.owner),
      model: printer.model.presence,
      bed_width: printer.bed_x&.to_f,
      bed_depth: printer.bed_y&.to_f,
      bed_height: printer.bed_z&.to_f,
      nozzles: printer.printer_nozzles.map { |nozzle| { size: nozzle.size.to_f, type: nozzle.print_nozzle_type&.name, default: nozzle.default? } },
      materials: printer.print_materials.sort_by(&:position).map(&:name),
      taking_prints: printer.active? && printer.taking_prints?,
      usable_by_me: usable,
      note: printer.note.presence,
      on_it_now: current.map { |print| print_json(print) }
    }
  end
end
