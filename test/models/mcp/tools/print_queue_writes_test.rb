require "test_helper"
require_relative "../../../support/mcp_print_queue_world"

# The 3D print queue write tools do what the pages do, through PrintQueue::Actions, and give
# back its refusals.
class Mcp::Tools::PrintQueueWritesTest < ActionDispatch::IntegrationTest
  include McpPrintQueueWorld

  LINK = "https://designs.example/bracket".freeze
  NOT_HELD = "Someone else has this print.".freeze
  NOT_ALLOWED = "You can't do that on this request.".freeze

  def find_request(value)
    PrintRequest.find_by_neat_id(value["id"])
  end

  def create_as(person, parts: [ { name: "Bracket", link: LINK } ], purpose: "Holds the camera", needed_by: "2030-01-15", **arguments)
    call_as(person, "create_print_request", parts: parts, purpose: purpose, **{ needed_by: needed_by }.compact, **arguments)
  end

  def take_as(person, print_request, expected_on: Date.tomorrow.iso8601, **arguments)
    call_as(person, "take_print_request", print_request_id: print_request.neat_id, expected_on: expected_on, **arguments)
  end

  def update_as(person, print, action, **arguments)
    call_as(person, "update_print", print_id: print.neat_id, action: action, **arguments)
  end

  test "create_print_request sends a request whose parts all have links, when asked to" do
    result = create_as(@world.requester, submit: true, title: "Camera mount", asap: true, parts: [
      { name: "Bracket", link: "designs.example/bracket", quantity: 4, material: "petg", color: PrintColor.find_by!(name: "Black").neat_id,
        strength: "Strong", units: "inches", supports: "no", orientation: "Flat side down", layer_height: 0.15, walls: 6, infill_percent: 60,
        must_fit: "The two holes", finishing: "Sand the edge", note: "One left, one right" },
      { name: "Knob", link: LINK }
    ])
    assert_nil result.error
    assert_equal [ true, [] ], result.value.values_at("sent", "needs_files")
    print_request = find_request(result.value["print_request"])
    assert_equal [ "open", @world.requester, "Camera mount", "Holds the camera", Date.new(2030, 1, 15) ],
      [ print_request.status, print_request.requested_by, print_request.title, print_request.purpose, print_request.needed_by ]
    assert_equal %w[submitted], print_request.events.map(&:action)
    assert_equal [ "2030-01-15", true ], result.value["print_request"].values_at("needed_by", "asap")

    part, knob = print_request.print_parts.to_a
    assert_equal [ 4, "https://designs.example/bracket", "PETG", "Black", "Strong", "inches", "no", "Flat side down", 0.15, 6, 60 ],
      [ part.quantity, part.url, part.print_material.name, part.print_color.name, part.print_strength.name, part.units, part.supports,
        part.orientation, part.layer_height.to_f, part.walls, part.infill_percent ]
    assert_equal [ "The two holes", "Sand the edge", "One left, one right" ], [ part.must_fit, part.finishing, part.note ]
    assert_equal [ 1, nil, nil ], [ knob.quantity, knob.print_material, knob.units ]
  end

  test "create_print_request keeps a draft and gives its page when a part needs a file, or when not asked to send" do
    result = create_as(@world.requester, submit: true, parts: [ { name: "Bracket", link: LINK }, { name: "Clip" } ])
    assert_equal [ false, [ "Clip" ] ], result.value.values_at("sent", "needs_files")
    print_request = find_request(result.value["print_request"])
    assert_predicate print_request, :draft?
    assert_match %r{\Ahttps?://.+/print_queue/requests/#{print_request.to_param}/edit\z}, result.value["print_request"]["url"]

    kept = create_as(@world.requester)
    assert_equal [ false, [], "draft" ], [ *kept.value.values_at("sent", "needs_files"), kept.value["print_request"]["status"] ]
  end

  test "create_print_request leaves nothing behind when it's refused" do
    {
      "Say what it's for." => { purpose: " ", submit: true },
      "Choose a due date." => { needed_by: nil, asap: true, submit: true },
      "Choose today or later." => { needed_by: "2020-01-15", submit: true },
      "Url must be a web link (https://...)" => { parts: [ { name: "Bracket", link: LINK }, { name: "Clip", link: "javascript:alert(1)" } ] },
      "Name can't be blank" => { parts: [ { name: " " } ] },
      "material must be one of: PLA, PETG, ABS, ASA, TPU (flexible), Nylon" => { parts: [ { name: "Clip", material: "Wood" } ] },
      "needed_by must be a date, YYYY-MM-DD" => { needed_by: "2030-02-31" }
    }.each do |message, arguments|
      assert_no_difference([ "PrintRequest.count", "PrintPart.count" ]) do
        assert_equal message, create_as(@world.requester, **arguments).error
      end
    end
    assert_not_nil create_as(@world.requester, parts: []).error
    assert_not_nil create_as(@world.requester, parts: [ { name: "Clip", file: "solid cube" } ]).error, "a file isn't quietly dropped"
  end

  test "create_print_request offers only a list's active rows" do
    PrintMaterial.find_by!(name: "PLA").retire!
    assert_match "material must be one of: PETG", create_as(@world.requester, parts: [ { name: "Clip", material: "PLA" } ]).error
  end

  test "create_print_request is for those who can ask" do
    (McpPrintQueueWorld::VIEWERS - %i[guardian]).each { |name| assert_nil create_as(viewer(name), submit: true).error, name }
    assert_no_difference("PrintRequest.count") { assert_equal "You can't ask for 3D prints.", create_as(@world.guardian).error }
  end

  test "take_print_request takes everything left, or some, for the print team only" do
    print_request = open_print_request(@world, parts: [ { name: "Bracket", quantity: 3 }, { name: "Knob" } ])
    %i[requester teammate club_manager admin].each do |name|
      assert_equal "Only the print team can take 3D prints.", take_as(viewer(name), print_request).error, name
    end

    bracket = print_request.print_parts.first
    printer = Printer.create!(name: "Garage printer", owner: @world.printer_a)
    some = take_as(@world.printer_a, print_request, parts: [ { part_id: bracket.neat_id, quantity: 2 } ], printer_id: printer.neat_id)
    assert_nil some.error
    print = PrintJob.find_by_neat_id(some.value["prints"].sole["id"])
    assert_equal [ @world.printer_a, 2, Date.tomorrow, printer ], [ print.person, print.quantity, print.expected_on, print.printer ]
    assert_equal "Being printed (2 of 4 taken)", some.value["print_request"]["status_text"]

    assert_equal "Someone just took this. Still to print: 1 × Bracket and 1 × Knob.",
      take_as(@world.printer_b, print_request, parts: [ { part_id: bracket.neat_id, quantity: 2 } ]).error
    rest = take_as(@world.resin_printer, print_request)
    assert_equal [ [ "Bracket", 1 ], [ "Knob", 1 ] ], rest.value["prints"].map { |one| one.values_at("part", "quantity") }
    assert_equal "Someone just took this. Nothing is left to take.", take_as(@world.printer_b, print_request).error
  end

  test "take_print_request refuses a bad date, a printer they can't use and a part listed twice" do
    print_request = open_print_request(@world, parts: [ { name: "Bracket", quantity: 3 } ])
    part_id = print_request.print_parts.first.neat_id
    theirs = Printer.create!(name: "Attic", owner: @world.printer_b)
    resting = Printer.create!(name: "Shop", taking_prints: false)

    assert_no_difference("PrintJob.count") do
      assert_equal "Choose today or a later day.", take_as(@world.printer_a, print_request, expected_on: Date.yesterday.iso8601).error
      assert_equal "Say when it will be ready.", take_as(@world.printer_a, print_request, expected_on: "soon").error
      assert_equal "Choose one of your own printers, or one of the group's.", take_as(@world.printer_a, print_request, printer_id: theirs.neat_id).error
      assert_equal "Shop isn't taking prints now.", take_as(@world.printer_a, print_request, printer_id: resting.neat_id).error
      assert_equal "Not found", take_as(@world.printer_a, print_request, printer_id: "prtr_nothing").error
      assert_equal "List each part once", take_as(@world.printer_a, print_request, parts: [ { part_id: part_id, quantity: 1 } ] * 2).error
    end
  end

  test "update_print moves a print from taken to picked up" do
    print = print_at(@world, :taken)
    assert_equal "printing", update_as(@world.printer_a, print, "start", filament_owner: "own").value["print"]["status"]
    later = 3.days.from_now.to_date.iso8601
    assert_equal later, update_as(@world.printer_a, print, "change_date", expected_on: later).value["print"]["expected_on"]
    printed = update_as(@world.printer_a, print, "printed", grams: 12.5)
    assert_equal [ "printed", nil ], [ printed.value["print"]["status"], printed.value["printing_again"] ]
    assert_equal [ 12.5, "own" ], print.reload.then { |one| [ one.grams.to_f, one.filament_owner ] }
    dropped = update_as(@world.printer_a, print, "drop_off", place: "print shelf")
    assert_equal [ "ready", "Print shelf", "Ready to pick up" ],
      [ *dropped.value["print"].values_at("status", "pickup_place"), dropped.value["print_request"]["status_text"] ]
    collected = update_as(@world.requester, print, "got_it")
    assert_equal [ "collected", "done" ], [ collected.value["print"]["status"], collected.value["print_request"]["status"] ]
    assert_equal %w[submitted taken started expected_changed printed dropped_off collected done], print.print_part.print_request.events.map(&:action)
  end

  test "update_print's start says what it's printed with, and printed counts the planned grams" do
    print = print_at(@world, :taken)
    assert_match "material must be one of: ", update_as(@world.printer_a, print, "start", material: "Wood").error
    started = update_as(@world.printer_a, print, "start", material: "petg", color: "Black", grams: 20, filament_owner: "own").value["print"]
    assert_equal %w[printing PETG Black], started.values_at("status", "material", "color")
    assert_equal "material, color and filament_owner are said at start", update_as(@world.printer_a, print, "printed", color: "Red").error
    assert_nil update_as(@world.printer_a, print, "printed").error
    assert_equal [ 20.0, "own" ], print.reload.then { |one| [ one.grams.to_f, one.filament_owner ] }

    skipped = print_at(@world, :taken)
    assert_equal "Red", update_as(@world.printer_a, skipped, "printed", color: "Red", grams: 5).value["print"]["color"]
  end

  test "update_print handles prints that didn't all come out" do
    print = print_at(@world, :printing, quantity: 5)
    assert_equal "Say what happens to the rest.", update_as(@world.printer_a, print, "printed", good: 3).error
    again = update_as(@world.printer_a, print, "printed", good: 3, rest: "again").value
    assert_equal [ [ "printed", 3 ], [ "taken", 2 ] ], again.values_at("print", "printing_again").map { |one| one.values_at("status", "quantity") }

    kept = PrintJob.find_by_neat_id(again["printing_again"]["id"])
    none = update_as(@world.printer_a, kept, "printed", good: 0, rest: "queue").value
    assert_equal [ "given_back", 2, nil ], [ none["print"]["status"], none["print_request"]["still_to_print"], none["printing_again"] ]
  end

  test "update_print doesn't mistake a print taken meanwhile for the one it's printing again" do
    print = print_at(@world, :printing, quantity: 5)
    meanwhile = 10.minutes.from_now
    original = PrintQueue::Actions.method(:printed)
    other = nil
    PrintQueue::Actions.define_singleton_method(:printed) do |taken, **options|
      other = taken.print_part.print_jobs.create!(person: taken.person, quantity: 1, expected_on: taken.expected_on, taken_at: meanwhile)
      original.call(taken, **options)
    end
    result = update_as(@world.printer_a, print, "printed", good: 3, rest: "again").value
    assert_equal 2, result["printing_again"]["quantity"]
    assert_not_equal other.neat_id, result["printing_again"]["id"]

    assert_nil update_as(@world.printer_a, PrintJob.find_by_neat_id(result["printing_again"]["id"]), "printed").value["printing_again"]
  ensure
    PrintQueue::Actions.define_singleton_method(:printed, original) if original
  end

  test "update_print lets each person do what their page does" do
    everyone = McpPrintQueueWorld::VIEWERS - %i[guardian]
    managers = %i[admin club_manager print_manager]
    [
      [ "start", :taken, {}, %i[printer_a], NOT_HELD ],
      [ "printed", :printing, {}, %i[printer_a], NOT_HELD ],
      [ "change_date", :taken, { expected_on: Date.tomorrow.iso8601 }, %i[printer_a], NOT_HELD ],
      [ "drop_off", :printed, { place: "Print shelf" }, %i[printer_a] + managers, NOT_HELD ],
      [ "give_back", :taken, { comment: "No time" }, %i[printer_a] + managers, NOT_ALLOWED ],
      [ "give_back", :printed, {}, managers, nil ],
      [ "got_it", :ready, {}, %i[requester follower], NOT_ALLOWED ]
    ].each do |action, status, details, allowed, refusal|
      everyone.each do |name|
        print = print_at(@world, status)
        PrintQueue::Actions.follow(print.print_part.print_request, by: @world.follower)
        result = update_as(viewer(name), print, action, **details)
        if name.in?(allowed)
          assert_nil result.error, "#{action} #{status} as #{name}"
        else
          assert_not_nil result.error, "#{action} #{status} as #{name}"
          assert_equal refusal, result.error, "#{action} #{status} as #{name}" if refusal
          assert_equal status.to_s, print.reload.status
        end
      end
      assert_equal "Not found", update_as(@world.guardian, print_at(@world, status), action, **details).error
    end
  end

  test "update_print refuses a step out of turn, an unknown place and an argument the action doesn't take" do
    print = print_at(@world, :taken)
    assert_equal "1 × Bracket isn't printed yet.", update_as(@world.printer_a, print, "drop_off", place: "Print shelf").error
    assert_equal "place must be one of: Print shelf, Handed to them", update_as(@world.printer_a, print, "drop_off", place: "My house").error
    assert_equal "Say where you left it.", update_as(@world.printer_a, print, "drop_off").error
    assert_equal "start doesn't take good", update_as(@world.printer_a, print, "start", good: 1).error
    assert_equal "Say when it will be ready.", update_as(@world.printer_a, print, "change_date").error
    assert_equal "1 × Bracket isn't waiting to be picked up.", update_as(@world.requester, print, "got_it").error
    assert_not_nil update_as(@world.requester, print, "problem").error
    assert_predicate print.reload, :taken?

    handed = update_as(@world.printer_a, print_at(@world, :printed), "drop_off", place: handed_over_place.neat_id)
    assert_equal [ "collected", "done" ], [ handed.value["print"]["status"], handed.value["print_request"]["status"] ]
  end

  test "someone who left the print team can still hand over what they started" do
    print = print_at(@world, :printing)
    leave_team(@world.printer_a, @world.printing)
    assert_nil update_as(@world.printer_a, print, "printed").error
    assert_nil update_as(@world.printer_a, print, "drop_off", place: "Print shelf").error
    assert_equal "Not found", update_as(@world.printer_a, print, "give_back").error
  end

  test "comment_on_print_request is for anyone who sees a sent request" do
    print_request = open_print_request(@world)
    (McpPrintQueueWorld::VIEWERS - %i[guardian]).each do |name|
      result = call_as(viewer(name), "comment_on_print_request", print_request_id: print_request.neat_id, comment: "From #{name}")
      assert_nil result.error, name
      event = print_request.events.reload.last
      assert_equal [ "commented", viewer(name), "From #{name}" ], [ event.action, event.actor, event.comment ]
      assert_equal [ print_request, event ], result.changed_records
    end
    assert_equal "Write a comment first.",
      call_as(@world.requester, "comment_on_print_request", print_request_id: print_request.neat_id, comment: " ").error
    assert_equal "Comments can be added once the request is sent.",
      call_as(@world.requester, "comment_on_print_request", print_request_id: draft_print_request(@world).neat_id, comment: "Hi").error
  end

  test "changes are recorded as the member's own" do
    result = take_as(@world.printer_a, open_print_request(@world))
    print = PrintJob.find_by_neat_id(result.value["prints"].sole["id"])
    assert_equal @world.printer_a.user.id, print.versions.last.whodunnit
  end
end
