require "test_helper"
require_relative "../../../support/mcp_print_queue_world"

# The 3D print queue read tools show each viewer what their pages show them, and refuse where
# the pages refuse.
class Mcp::Tools::PrintQueueReadsTest < ActionDispatch::IntegrationTest
  include McpPrintQueueWorld

  ASKERS = McpPrintQueueWorld::VIEWERS - %i[guardian]
  PRINT_TEAM = %i[admin club_manager printer_a printer_b print_manager resin_printer].freeze

  setup do
    @draft = draft_print_request(@world, parts: [ { name: "Draft clip" } ])
    @open = open_print_request(@world, parts: [ { name: "Bracket", quantity: 3, print_strength_id: PrintStrength.find_by!(name: "Strong").id, walls: 4,
      print_material_id: PrintMaterial.find_by!(name: "PETG").id, note: "Mind the edge" }, { name: "Knob", file: nil, url: "https://designs.example/knob" } ])
    @ready = print_at(@world, :ready).print_part.print_request
    @done = print_at(@world, :collected).print_part.print_request
    PrintQueue::Actions.follow(@open, by: @world.follower)
    @requests = [ @draft, @open, @ready, @done ]
  end

  test "list_print_requests lists sent requests to everyone who can ask, a draft only to its requester" do
    sent = [ @open, @ready, @done ].map(&:neat_id)
    (ASKERS - %i[requester]).each { |name| assert_equal sent.sort, ids_of(value_as(viewer(name), "list_print_requests")).sort, name }
    assert_equal @requests.sort_by(&:number).reverse.map(&:neat_id), ids_of(value_as(@world.requester, "list_print_requests"))
    assert_equal "Not allowed", call_as(@world.guardian, "list_print_requests").error
  end

  test "someone who can't ask any more still lists their own" do
    leave_team(@world.requester, @world.robotics)
    assert_equal @requests.map(&:neat_id).sort, ids_of(value_as(@world.requester, "list_print_requests")).sort
    other = open_print_request(@world, by: @world.teammate)
    assert_not_includes ids_of(value_as(@world.requester, "list_print_requests")), other.neat_id
  end

  test "list_print_requests filters by status, mine and waiting for someone, in queue order" do
    first = open_print_request(@world, by: @world.teammate, needed_by: 3.days.from_now.to_date)
    PrintQueue::Actions.set_do_first(@open, by: @world.print_manager)
    print_at(@world, :taken)

    assert_equal [ @done.neat_id ], ids_of(value_as(@world.printer_a, "list_print_requests", status: "done"))
    assert_equal [ @open.neat_id ], ids_of(value_as(@world.follower, "list_print_requests", mine: true))
    assert_equal [ first.neat_id ], ids_of(value_as(@world.teammate, "list_print_requests", mine: true))
    assert_empty ids_of(value_as(@world.printer_a, "list_print_requests", mine: true))
    assert_equal [ @open.neat_id, first.neat_id ], ids_of(value_as(@world.printer_a, "list_print_requests", waiting_for_someone: true))
    assert_empty ids_of(value_as(@world.printer_a, "list_print_requests", waiting_for_someone: true, status: "done"))

    page = value_as(@world.printer_a, "list_print_requests", limit: 1)
    assert_equal [ 1, true ], [ page["items"].size, page["truncated"] ]
  end

  test "a listed request says what the list says" do
    item = value_as(@world.printer_a, "list_print_requests", waiting_for_someone: true)["items"].first
    assert_equal [ @open.number, "Bracket", "open", "Waiting for someone to print it", 2, 4, false ],
      item.values_at("number", "title", "status", "status_text", "part_count", "still_to_print", "do_first")
    assert_equal @world.requester.neat_id, item["requested_by"]["id"]
    assert_match %r{/print_queue/requests/#{@open.to_param}\z}, item["url"]
  end

  test "list_print_requests asks no more queries for more requests" do
    count = -> do
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { value_as(@world.printer_a, "list_print_requests") }
      queries
    end
    count.call
    before = count.call
    3.times { print_at(@world, :printing) }
    assert_equal before, count.call
  end

  test "get_print_request opens for whoever sees the request" do
    McpPrintQueueWorld::VIEWERS.each do |name|
      @requests.each do |print_request|
        result = call_as(viewer(name), "get_print_request", print_request_id: print_request.neat_id)
        PrintQueue::Current.reset
        seen = PrintRequestPolicy.new(viewer(name).user, print_request).show?
        assert_equal [ seen ? nil : "Not found" ], [ result.error ], "#{name} #{print_request.display_title}"
        assert_equal seen, name == :requester || (name != :guardian && print_request != @draft)
      end
    end
  end

  test "a request someone can't see answers as one that doesn't exist" do
    unknown = { print_request_id: PrintRequest.neat_id(SecureRandom.uuid) }
    print = @ready.print_jobs.first
    { @world.guardian => @open, @world.printer_a => @draft }.each do |person, hidden|
      PrintQueue::Current.reset
      hidden = { print_request_id: hidden.neat_id }
      assert_equal "Not found", assert_same_tool_answer("get_print_request", user: person.user, hidden: hidden, unknown: unknown)[:error]
      { "take_print_request" => { expected_on: Date.current.iso8601 }, "comment_on_print_request" => { comment: "Hi" } }.each do |name, rest|
        assert_equal "Not found", assert_same_tool_answer(name, user: person.user, hidden: hidden.merge(rest), unknown: unknown.merge(rest))[:error]
      end
    end
    assert_equal "Not found", assert_same_tool_answer("update_print", user: @world.guardian.user, hidden: { print_id: print.neat_id, action: "got_it" },
      unknown: { print_id: PrintJob.neat_id(SecureRandom.uuid), action: "got_it" })[:error]
  end

  test "someone who left the print team sees only the requests they still have a print of" do
    held = print_at(@world, :printing).print_part.print_request
    leave_team(@world.printer_a, @world.printing)
    assert_nil call_as(@world.printer_a, "get_print_request", print_request_id: held.neat_id).error
    assert_equal "Not found", call_as(@world.printer_a, "get_print_request", print_request_id: @open.neat_id).error
    assert_equal 1, value_as(@world.printer_a, "prints_waiting_on_me")["to_print"].size
    assert_equal "Not allowed", call_as(@world.printer_a, "list_printers").error
  end

  test "get_print_request gives the parts, how to print them, who has what, the followers and the timeline" do
    print = PrintQueue::Actions.take(@open, by: @world.printer_a, expected_on: Date.tomorrow, parts: { @open.print_parts.first.id => 2 }).first
    PrintQueue::Actions.comment(@open, by: @world.follower, comment: "Which printer?")
    request = value_as(@world.requester, "get_print_request", print_request_id: @open.neat_id)

    assert_equal [ "Holds the camera", "Being printed (2 of 4 taken)" ], request.values_at("purpose", "status_text")
    bracket, knob = request["parts"]
    assert_equal [ "Bracket", 3, 1, 1, "PETG", nil, "Strong", "mm", "Mind the edge", false ],
      bracket.values_at("name", "quantity", "still_to_print", "can_be_taken", "material", "color", "strength", "units", "note", "needs_file")
    assert_equal [ [ "cube-binary.stl", "model", 1, false, true ] ], bracket["files"].map { |file| file.values_at("filename", "kind", "version", "old", "kept") }
    assert_equal file_fixture("print_queue/cube-binary.stl").size, bracket["files"].first["bytes"]
    assert_equal [ "https://designs.example/knob", [] ], knob.values_at("link", "files")
    assert_equal [ [ print.neat_id, 2, "taken", @world.printer_a.neat_id, Date.tomorrow.iso8601, false ] ],
      bracket["prints"].map { |one| [ one["id"], one["quantity"], one["status"], one["person"]["id"], one["expected_on"], one["mine"] ] }
    assert_equal [ @world.follower.neat_id ], request["followers"].map { |person| person["id"] }
    assert_equal %w[submitted taken commented], request["timeline"].map { |event| event["action"] }
    assert_equal [ [ "2 × Bracket" ], [ { "field" => "expected_on", "before" => nil, "after" => Date.tomorrow.iso8601 } ] ],
      request["timeline"].second.values_at("prints", "changes")
    assert_equal "Which printer?", request["timeline"].last["comment"]
  end

  test "printers and the numbers behind a strength show only to the print team and its managers" do
    printer = Printer.create!(name: "Garage printer", owner: @world.printer_a)
    PrintQueue::Actions.take(@open, by: @world.printer_a, expected_on: Date.current, printer: printer)
    ASKERS.each do |name|
      part = value_as(viewer(name), "get_print_request", print_request_id: @open.neat_id)["parts"].first
      assert_equal({ "layer_height_mm" => nil, "walls" => 4, "infill_percent" => nil }, part["asked_for"], name)
      if name.in?(PRINT_TEAM)
        assert_equal({ "layer_height_mm" => 0.2, "walls" => 4, "infill_percent" => 40 }, part["print_with"], name)
        assert_equal "Garage printer", part["prints"].first["printer"]["name"], name
      else
        assert_nil part["print_with"], name
        assert_nil part["prints"].first["printer"], name
      end
    end
  end

  test "no tool gives a file's contents or a link to one" do
    [ [ "get_print_request", { print_request_id: @open.neat_id } ], [ "list_print_requests", {} ], [ "prints_waiting_on_me", {} ] ].each do |name, arguments|
      json = value_as(@world.requester, name, **arguments).to_json
      assert_no_match(/active_storage|rails\/|print_queue\/files|download|#{@open.print_parts.first.current_file.file.blob.key}/, json, name)
    end
  end

  test "get_print_request marks old versions and cleared files, and leaves out prints given back" do
    part = @open.print_parts.first
    print = PrintQueue::Actions.take(@open, by: @world.printer_a, expected_on: Date.current, parts: { part.id => 1 }).first
    PrintQueue::Actions.start(print, by: @world.printer_a)
    PrintQueue::Actions.replace_file(part, print_upload("cube-text.stl"), by: @world.requester)
    back = PrintQueue::Actions.take(@open, by: @world.printer_b, expected_on: Date.current, parts: { part.id => 1 }).first
    PrintQueue::Actions.give_back(back, by: @world.printer_b)
    part.print_files.find_by(version: 1).file.purge

    json = value_as(@world.teammate, "get_print_request", print_request_id: @open.neat_id)["parts"].first
    assert_equal [ [ 1, true, false ], [ 2, false, true ] ], json["files"].map { |file| file.values_at("version", "old", "kept") }
    assert_equal [ [ print.neat_id, true ] ], json["prints"].map { |one| one.values_at("id", "from_old_version") }
  end

  test "a change to the whole request names no part, even with a single print held" do
    part = @open.print_parts.first
    PrintQueue::Actions.take(@open, by: @world.printer_a, expected_on: Date.current, parts: { part.id => 1 })
    PrintQueue::Actions.edit(@open, { purpose: "Holds the sensor" }, by: @world.requester)
    PrintQueue::Actions.edit_part(part, { note: "Mind both edges" }, by: @world.requester)
    PrintQueue::Actions.cancel(@open, by: @world.requester)
    declined = print_at(@world, :taken).print_part.print_request
    PrintQueue::Actions.decline(declined, by: @world.print_manager)

    timeline = value_as(@world.requester, "get_print_request", print_request_id: @open.neat_id)["timeline"]
    assert_equal [ [ "submitted", nil ], [ "taken", "Bracket" ], [ "edited", nil ], [ "edited", "Bracket" ], [ "cancelled", nil ] ],
      timeline.map { |event| event.values_at("action", "part") }
    last = value_as(@world.requester, "get_print_request", print_request_id: declined.neat_id)["timeline"].last
    assert_equal [ "declined", nil, [] ], last.values_at("action", "part", "prints")
  end

  test "a finished request has nothing left to print and needs no files" do
    PrintQueue::Actions.cancel(@open, by: @world.requester)
    @open.print_parts.first.update!(waiting_for_file: true)
    cancelled = value_as(@world.requester, "get_print_request", print_request_id: @open.neat_id)
    assert_equal 0, cancelled["still_to_print"]
    assert_equal [ [ 0, false ] ] * 2, cancelled["parts"].map { |part| part.values_at("still_to_print", "waiting_for_new_file") }
    assert_equal 0, value_as(@world.requester, "list_print_requests", status: "cancelled")["items"].sole["still_to_print"]

    [ @open, @done ].each do |print_request|
      print_request.print_parts.flat_map(&:print_files).each { |file| file.file.purge }
      parts = value_as(@world.requester, "get_print_request", print_request_id: print_request.neat_id)["parts"]
      assert_equal [ false ], parts.map { |part| part["needs_file"] }.uniq, print_request.status
    end
  end

  test "a part needs a file while there's something to print and nothing to print it from" do
    draft = draft_print_request(@world, parts: [ { name: "Clip", file: nil }, { name: "Bracket" } ])
    parts = value_as(@world.requester, "get_print_request", print_request_id: draft.neat_id)["parts"]
    assert_equal [ true, false ], parts.map { |part| part["needs_file"] }
  end

  test "the filament used, and whose, shows to nobody, as on the page" do
    print = print_at(@world, :taken)
    print_request = print.print_part.print_request
    PrintQueue::Actions.printed(print, by: @world.printer_a, grams: 12.5, filament_owner: "own")

    ASKERS.each do |name|
      changes = value_as(viewer(name), "get_print_request", print_request_id: print_request.neat_id)["timeline"].last["changes"]
      shown = changes.to_h { |change| change.values_at("field", "after") }
      assert_equal({ "good" => 1, "of" => 1 }, shown, name)
    end
  end

  test "prints_waiting_on_me gives each person their own next steps" do
    PrintQueue::Actions.ask_for_changes(@open, by: @world.printer_a, comment: "Too thin")
    late = print_at(@world, :taken, by: @world.printer_b, expected_on: Date.current)
    late.update_columns(expected_on: 2.days.ago.to_date)

    requester = value_as(@world.requester, "prints_waiting_on_me")
    assert_equal [ [ "collect", @ready.neat_id, [ "Print shelf" ] ], [ "update", @open.neat_id, [] ] ],
      requester["items"].map { |item| [ item["kind"], item["print_request"]["id"], item["places"] ] }.sort
    assert_equal "Too thin", requester["items"].find { |item| item["kind"] == "update" }["comment"]
    assert_equal [ [], 0 ], requester.values_at("to_print", "waiting_for_someone")

    printer = value_as(@world.printer_b, "prints_waiting_on_me")
    assert_equal [ [ "overdue", nil, 1, [ late.neat_id ] ] ], printer["items"].map { |item| item.values_at("kind", "print_request", "count", "print_ids") }
    assert_equal [ [ late.neat_id, true, true ] ], printer["to_print"].map { |print| print.values_at("id", "late", "mine") }
    assert_equal late.print_part.print_request.neat_id, printer["to_print"].first["print_request"]["id"]
  end

  test "prints_waiting_on_me counts what waits for someone for the print team and its managers, and is empty for the others" do
    PRINT_TEAM.each { |name| assert_equal 1, value_as(viewer(name), "prints_waiting_on_me")["waiting_for_someone"], name }
    %i[follower teammate builder guardian].each do |name|
      assert_equal({ "items" => [], "to_print" => [], "waiting_for_someone" => 0 }, value_as(viewer(name), "prints_waiting_on_me"), name)
    end
  end

  test "list_printers is for the print team and its managers" do
    group = Printer.create!(name: "Zed", model: "Core", bed_x: 250, print_materials: [ PrintMaterial.find_by!(name: "PLA") ])
    hardened = PrintNozzleType.find_by!(name: "Hardened")
    [ [ 0.4, hardened ], [ 0.2, nil ] ].each { |size, type| group.printer_nozzles.create!(size: size, print_nozzle_type: type) }
    own = Printer.create!(name: "Attic", owner: @world.printer_a, taking_prints: false)
    old = Printer.create!(name: "Old one", active: false)
    print = PrintQueue::Actions.take(@open, by: @world.printer_a, expected_on: Date.current, parts: { @open.print_parts.first.id => 1 }, printer: group).first
    PrintQueue::Actions.start(print, by: @world.printer_a)

    PRINT_TEAM.each { |name| assert_equal [ group.neat_id, own.neat_id ], ids_of(value_as(viewer(name), "list_printers")), name }
    (McpPrintQueueWorld::VIEWERS - PRINT_TEAM).each { |name| assert_equal "Not allowed", call_as(viewer(name), "list_printers").error, name }
    assert_equal [ old.neat_id ], ids_of(value_as(@world.printer_b, "list_printers", retired: true))

    zed, attic = value_as(@world.printer_a, "list_printers")["items"]
    assert_equal [ nil, "Core", 250.0, nil, [ "PLA" ], true, true ],
      zed.values_at("owner", "model", "bed_width", "bed_depth", "materials", "taking_prints", "usable_by_me")
    assert_equal [ [ 0.4, "Hardened", true ], [ 0.2, nil, false ] ], zed["nozzles"].map { |nozzle| nozzle.values_at("size", "type", "default") }
    assert_empty attic["nozzles"]
    assert_equal [ print.neat_id ], zed["on_it_now"].map { |one| one["id"] }
    assert_equal [ @world.printer_a.neat_id, false, true ], [ attic["owner"]["id"], attic["taking_prints"], attic["usable_by_me"] ]
    assert_equal [ true, false ], value_as(@world.printer_b, "list_printers")["items"].map { |printer| printer["usable_by_me"] }
    assert_equal [ false, false ], value_as(@world.club_manager, "list_printers")["items"].map { |printer| printer["usable_by_me"] }, "they don't print"
  end
end
