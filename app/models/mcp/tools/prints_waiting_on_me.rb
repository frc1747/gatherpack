# The viewer's next steps in the 3D print queue, as Home and To print list them
# (PrintQueue::WaitingOn): their requests sent back for changes or waiting for a fixed design,
# prints ready to pick up, prints past the date they gave, the prints they have in hand, and for
# the print team and its managers how many requests wait for someone to take them. It holds only
# the viewer's own requests, those they follow and can still see, and their own prints, so
# there's nothing more to check. Needs the print queue feature.
class Mcp::Tools::PrintsWaitingOnMe < Mcp::Tool
  include Mcp::PrintRecords

  KINDS = %w[update fix collect overdue].freeze

  tool_name "prints_waiting_on_me"
  description "Your next steps in 3D printing, soonest needed first: your requests sent back for changes, with the comment " \
    "(update), parts whose design you said you'd fix (fix), prints ready to pick up and where (collect), and your prints past " \
    "the date you gave (overdue). Also the prints you've taken and not handed over (to_print), and for the print team how many " \
    "requests wait for someone."
  scope :read
  feature :print_queue
  input_schema(properties: {})
  output_schema(
    type: "object",
    properties: {
      items: {
        type: "array",
        items: {
          type: "object",
          properties: {
            kind: { type: "string", enum: KINDS },
            print_request: { anyOf: [ Mcp::PrintRecords::REQUEST_REF_SCHEMA, { type: "null" } ] },
            count: { type: %w[integer null] },
            needed_by: Mcp::PrintRecords::NULLABLE_STRING,
            asap: { type: "boolean" },
            comment: Mcp::PrintRecords::NULLABLE_STRING,
            places: { type: "array", items: { type: "string" } },
            print_ids: { type: "array", items: { type: "string" } }
          },
          required: %w[kind print_request count needed_by asap comment places print_ids]
        }
      },
      to_print: {
        type: "array",
        items: {
          type: "object",
          properties: Mcp::PrintRecords::PRINT_SCHEMA[:properties].merge(print_request: Mcp::PrintRecords::REQUEST_REF_SCHEMA),
          required: Mcp::PrintRecords::PRINT_SCHEMA[:required] + %w[print_request]
        }
      },
      waiting_for_someone: { type: "integer" }
    },
    required: %w[items to_print waiting_for_someone]
  )

  def call
    waiting = PrintQueue::WaitingOn.for(ctx.person)
    prints = waiting.mine_to_print
    ActiveRecord::Associations::Preloader.new(records: prints, associations: { print_part: { print_request: :print_parts } }).call
    {
      items: waiting.todos.map { |todo| todo_json(todo) },
      to_print: prints.map { |print| print_json(print).merge(print_request: print_request_ref_json(print.print_part.print_request)) },
      waiting_for_someone: waiting.waiting_count
    }
  end

  private

  def todo_json(todo)
    {
      kind: todo.kind.to_s,
      print_request: todo.print_request && print_request_ref_json(todo.print_request),
      count: todo.count,
      needed_by: date_json(todo.needed_by),
      asap: todo.asap ? true : false,
      comment: todo.comment.presence,
      places: Array(todo.places),
      print_ids: Array(todo.prints).map(&:neat_id)
    }
  end
end
