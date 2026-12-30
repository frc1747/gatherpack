# Moves one print on a step, as its buttons on To print and the request page do
# (PrintQueue::PrintsController's steps).
#
# Mirrors: the print is found in policy_scope(PrintJob), and PrintQueue::Actions does the step:
# start, printed, change_expected by whoever has it; drop_off by them or a manager; give_back by
# them while it isn't finished, or a manager, also of a printed one that never turned up; collect
# by the requester or a follower. Its refusals come back with the page's message. A place is one
# of the group's active Pickup places; one marked handed over counts as picked up. An argument
# another action takes is refused rather than dropped. Reporting a problem is done on the page.
# Needs the print queue feature.
class Mcp::Tools::UpdatePrint < Mcp::Tool
  include Mcp::PrintRecords

  # Each action with the arguments it takes.
  ACTIONS = {
    "start" => %i[material color grams filament_owner],
    "printed" => %i[good rest material color grams filament_owner],
    "drop_off" => %i[place],
    "change_date" => %i[expected_on],
    "give_back" => %i[comment],
    "got_it" => []
  }.freeze

  tool_name "update_print"
  description "Move one 3D print on. For whoever has it: start (material, color, grams and " \
    "filament_owner: what the slicer says it will use; a material or color left out is the one asked for); printed (good: how many came out, and if fewer than all, rest: " \
    "again to keep the others or queue to put them back); drop_off (place: where it was left); change_date (expected_on); " \
    "give_back, before it's finished. Managers can also drop off or put back someone else's. For the requester and followers: " \
    "got_it, once it's ready to pick up. Returns the print, its request, and the new print when the rest will be printed again."
  scope :write
  feature :print_queue
  input_schema(
    properties: {
      print_id: { type: "string", description: "The print's ID (prj_), from get_print_request or prints_waiting_on_me" },
      action: { type: "string", enum: ACTIONS.keys },
      good: { type: "integer", minimum: 0, maximum: PrintPart::MAX_QUANTITY, description: "printed: how many came out (default all)" },
      rest: { type: "string", enum: %w[again queue], description: "printed, when fewer came out: print the rest again, or put them back in the queue" },
      material: { type: "string", description: "start, or printed when it was never started: the filament it's printed in, if not the one asked for" },
      color: { type: "string", description: "start, or printed when it was never started: its color, if not the one asked for" },
      grams: { type: "number", minimum: 0, maximum: 999_999,
        description: "start: grams the slicer plans. printed: grams really used, only if that isn't what was planned" },
      filament_owner: { type: "string", enum: PrintJob::FILAMENT_OWNERS.keys, description: "start, or printed when it was never started: whose filament, the group's or their own" },
      place: { type: "string", description: "drop_off: the pickup place's name, like \"Print shelf\"" },
      expected_on: { type: "string", format: "date", description: "change_date: when it will be ready (YYYY-MM-DD), today or later" },
      comment: { type: "string", description: "give_back: why. Optional; the requester sees it." }
    },
    required: %w[print_id action],
    closed: true
  )
  output_schema(
    type: "object",
    properties: {
      print: Mcp::PrintRecords::PRINT_SCHEMA,
      printing_again: { anyOf: [ Mcp::PrintRecords::PRINT_SCHEMA, { type: "null" } ] },
      print_request: Mcp::PrintRecords::REQUEST_SCHEMA
    },
    required: %w[print printing_again print_request]
  )

  def call(print_id:, action:, **details)
    extra = details.keys - ACTIONS.fetch(action)
    invalid_argument!("#{action} doesn't take #{extra.to_sentence}") if extra.any?

    print = ctx.find(PrintJob, print_id)
    before = print.print_part.print_jobs.ids
    invalid_argument!("material, color and filament_owner are said at start") if action == "printed" && !print.taken? && details.keys.intersect?(%i[material color filament_owner])

    print_action { step(print, action, details) }
    print = PrintJob.find(print.id)
    again = printed_again(print, before) if action == "printed" && details[:rest] == "again" && print.printed?
    print_request = print.print_part.print_request
    changed!(print, *again, print_request)
    { print: print_json(print), printing_again: again && print_json(again), print_request: print_request_json(print_request) }
  end

  private

  def step(print, action, details)
    by = ctx.person
    case action
    when "start" then PrintQueue::Actions.start(print, by: by, **filament(details))
    when "printed" then PrintQueue::Actions.printed(print, by: by, **filament(details))
    when "drop_off"
      PrintQueue::Actions.drop_off(print, by: by, place: print_list_row(PrintPickupPlace, details[:place], "place"))
    when "change_date" then PrintQueue::Actions.change_expected(print, by: by, on: details[:expected_on])
    when "give_back" then PrintQueue::Actions.give_back(print, by: by, comment: details[:comment])
    when "got_it" then PrintQueue::Actions.collect(print, by: by)
    end
  end

  # The details with the lists' rows for their names.
  def filament(details)
    rows = { material: PrintMaterial, color: PrintColor }.slice(*details.keys)
    details.merge(rows.to_h { |field, list| [ field, print_list_row(list, details[field], field.to_s) ] })
  end

  # The print the action made for those that didn't come out, and not one the same person took in
  # another window meanwhile: it keeps the first one's time.
  def printed_again(print, before)
    print.print_part.print_jobs.taken.where(person_id: print.person_id, taken_at: print.taken_at).where.not(id: before).first
  end
end
