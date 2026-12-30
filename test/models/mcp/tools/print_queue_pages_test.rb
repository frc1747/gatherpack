require "test_helper"
require_relative "../../../support/mcp_print_queue_world"

# The 3D print queue tools beside the pages they mirror, for each viewer: what a page shows the
# tool gives, and what a page's button does or refuses the tool does or refuses.
class Mcp::Tools::PrintQueuePagesTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include McpPrintQueueWorld

  VIEWERS = McpPrintQueueWorld::VIEWERS

  # The block's page request, made as this person.
  def as(person)
    PrintQueue::Current.reset
    sign_in person.user
    yield
    response
  ensure
    sign_out person.user
    PrintQueue::Current.reset
  end

  # The page this person gets, or nil when they're turned away.
  def page_for(person, path)
    page = as(person) { get path }
    Nokogiri::HTML5(page.body) if page.status == 200
  end

  # The records with an element of their own (dom_id) inside selector.
  def shown_in(page, selector, records)
    ids = page.css("#{selector} [id]").map { |element| element["id"] }
    records.select { |record| ids.include?(ActionView::RecordIdentifier.dom_id(record)) }.map(&:neat_id).sort
  end

  test "the reads open and list what the pages do" do
    requests = [ draft_print_request(@world), open_print_request(@world), *%i[ready collected].map { |status| print_at(@world, status).print_part.print_request } ]
    PrintQueue::Actions.follow(requests.second, by: @world.follower)
    printer = Printer.create!(name: "Garage printer", owner: @world.printer_a)

    VIEWERS.each do |name|
      person = viewer(name)
      requests.each do |print_request|
        opens = page_for(person, print_queue_request_path(print_request)).present?
        assert_equal opens, call_as(person, "get_print_request", print_request_id: print_request.neat_id).error.nil?, "#{name} #{print_request.status}"
      end

      { "all" => {}, "mine" => { mine: true }, "done" => { status: "done" } }.each do |show, filters|
        page = page_for(person, print_queue_requests_path(show: show))
        result = call_as(person, "list_print_requests", **filters)
        assert_equal page.present?, result.error.nil?, "#{name} #{show}"
        next if page.nil?

        links = page.css("a[href]").map { |link| link["href"][%r{/print_queue/requests/([^/?]+)}, 1] }
        listed = requests.select { |print_request| links.include?(print_request.to_param) }
        assert_equal listed.map(&:neat_id).sort, ids_of(result.value).sort, "#{name} #{show}"
      end

      page = page_for(person, print_queue_printers_path)
      result = call_as(person, "list_printers")
      assert_equal page.present?, result.error.nil?, name
      assert_equal [ printer.neat_id ], ids_of(result.value), name if page
    end
  end

  test "prints_waiting_on_me gives the prints and the count To print does" do
    prints = [ print_at(@world, :taken), print_at(@world, :printed), print_at(@world, :printing, by: @world.printer_b),
      print_at(@world, :ready), print_at(@world, :printing, by: @world.resin_printer) ]
    waiting = [ open_print_request(@world), open_print_request(@world, by: @world.teammate) ]
    leave_team(@world.resin_printer, @world.resin)

    VIEWERS.each do |name|
      page = page_for(viewer(name), print_queue_prints_path)
      result = value_as(viewer(name), "prints_waiting_on_me")
      mine = result["to_print"].map { |print| print["id"] }.sort
      if page
        assert_equal shown_in(page, "#my_prints", prints), mine, name
        assert_equal shown_in(page, "#waiting_requests", waiting).size, result["waiting_for_someone"], name
      else
        assert_equal [ [], 0 ], [ mine, result["waiting_for_someone"] ], name
      end
    end
    assert_equal 2, value_as(@world.printer_a, "prints_waiting_on_me")["to_print"].size
    assert_equal 1, value_as(@world.resin_printer, "prints_waiting_on_me")["to_print"].size, "still theirs to hand over"
  end

  test "the timeline names the parts and prints the page does" do
    print_request = open_print_request(@world, parts: [ { name: "Bracket", quantity: 3 }, { name: "Knob" } ])
    bracket, knob = print_request.print_parts.to_a
    print = PrintQueue::Actions.take(print_request, by: @world.printer_a, expected_on: Date.current, parts: { bracket.id => 1 }).first
    PrintQueue::Actions.edit(print_request, { purpose: "Holds the sensor" }, by: @world.requester)
    PrintQueue::Actions.edit_part(bracket, { note: "Mind the edge" }, by: @world.requester)
    PrintQueue::Actions.edit_part(knob, { note: "Any color" }, by: @world.requester)
    PrintQueue::Actions.add_file(bracket, print_upload("drawing.pdf"), by: @world.requester)
    PrintQueue::Actions.replace_file(bracket, print_upload, by: @world.requester)
    PrintQueue::Actions.start(print, by: @world.printer_a)
    PrintQueue::Actions.take(print_request, by: @world.printer_b, expected_on: Date.current)
    PrintQueue::Actions.comment(print_request, by: @world.follower, comment: "Nice")
    PrintQueue::Actions.follow(print_request, by: @world.follower)
    PrintQueue::Actions.cancel(print_request, by: @world.requester)
    # One print held, so its entry has a part the page leaves out.
    declined = print_at(@world, :taken).print_part.print_request
    PrintQueue::Actions.decline(declined, by: @world.print_manager)

    (VIEWERS - %i[guardian]).each do |name|
      [ print_request, declined ].each do |one|
        page = page_for(viewer(name), print_queue_request_path(one))
        # Each entry's first line is "what happened · what to".
        on_page = page.css("#timeline li[id] > div:first-child").map { |line| line.text.strip.split(" · ", 2).second }
        timeline = value_as(viewer(name), "get_print_request", print_request_id: one.neat_id)["timeline"]
        assert_equal on_page, timeline.map { |event| event["prints"].to_sentence.presence || event["part"] }, "#{name} #{one.status}"
      end
    end
  end

  # What a step changes, to compare a print moved on by the page with one moved on by the tool.
  def state_of(print)
    print.reload
    others = PrintJob.where(print_part_id: print.print_part_id).where.not(id: print.id)
    [ print.slice(:status, :quantity, :expected_on, :pickup_place_id, :print_material_id, :planned_grams, :grams, :filament_owner), others.map { |one| one.slice(:status, :quantity) },
      PrintRequest.find(print.print_part.print_request_id).status ]
  end

  test "each step of a print does, or refuses, what the page's does for each viewer" do
    later = 5.days.from_now.to_date.iso8601
    refused = Hash.new(0)
    [
      [ "start", :taken, :start, { print_material_id: PrintMaterial.find_by!(name: "PETG").id, grams: "7.5", filament_owner: "own" }, { material: "PETG", grams: 7.5, filament_owner: "own" } ],
      [ "printed", :printing, :printed, { good: 1, rest: "again", grams: "7.5" }, { good: 1, rest: "again", grams: 7.5 } ],
      [ "drop_off", :printed, :drop_off, { pickup_place_id: print_shelf.id }, { place: "Print shelf" } ],
      [ "change_date", :taken, :expected, { expected_on: later }, { expected_on: later } ],
      [ "give_back", :taken, :give_back, { comment: "No time" }, { comment: "No time" } ],
      [ "give_back", :printed, :give_back, {}, {} ],
      [ "got_it", :ready, :collect, {}, {} ],
      [ "got_it", :printed, :collect, {}, {} ]
    ].each do |action, status, step, params, arguments|
      VIEWERS.each do |name|
        by_page, by_tool = Array.new(2) do
          print_at(@world, status, quantity: 2).tap { |print| PrintQueue::Actions.follow(print.print_part.print_request, by: @world.follower) }
        end
        before = state_of(by_page)
        as(viewer(name)) { post url_for(controller: "print_queue/prints", action: step, id: by_page.to_param, only_path: true), params: params }
        result = call_as(viewer(name), "update_print", print_id: by_tool.neat_id, action: action, **arguments)

        message = "#{action} #{status} as #{name}"
        assert_equal state_of(by_page), state_of(by_tool), message
        assert_equal state_of(by_page) == before, result.error.present?, message
        refused[[ action, status ]] += 1 if result.error
      end
    end
    assert_equal [ 10, 10, 7, 10, 7, 8, 9, 11 ], refused.values, "how many of the #{VIEWERS.size} viewers each step is refused to"
  end

  test "taking a request does, or refuses, what the page does for each viewer" do
    printer = Printer.create!(name: "Shop")
    tomorrow = Date.tomorrow.iso8601
    taken = VIEWERS.select do |name|
      by_page, by_tool = Array.new(2) { open_print_request(@world, parts: [ { name: "Bracket", quantity: 3 }, { name: "Knob" } ]) }
      as(viewer(name)) do
        post print_queue_prints_path, params: { print_request_id: by_page.id, expected_on: tomorrow, printer_id: printer.id, parts: { by_page.print_parts.first.id => 2 } }
      end
      call_as(viewer(name), "take_print_request", print_request_id: by_tool.neat_id, expected_on: tomorrow, printer_id: printer.neat_id,
        parts: [ { part_id: by_tool.print_parts.first.neat_id, quantity: 2 } ])
      on_page, on_tool = [ by_page, by_tool ].map do |one|
        PrintJob.where(print_part_id: one.print_parts.map(&:id)).map { |print| print.slice(:person_id, :quantity, :expected_on, :printer_id, :status) }
      end
      assert_equal on_page, on_tool, name
      on_tool.any?
    end
    assert_equal %i[printer_a printer_b print_manager resin_printer], taken
  end

  test "asking for a print and commenting do, or refuse, what the pages do for each viewer" do
    link = "https://designs.example/bracket"
    VIEWERS.each do |name|
      person = viewer(name)
      made = lambda do |&block|
        before = PrintRequest.where(requested_by: person).ids
        block.call
        PrintRequest.where(requested_by: person).where.not(id: before).to_a
      end
      by_page = made.call do
        as(person) { post print_queue_requests_path, params: { send_request: "1", print_request: { purpose: "Holds it", needed_by: "2030-01-15", link: { url: link, name: "Bracket" } } } }
      end
      by_tool = made.call { call_as(person, "create_print_request", purpose: "Holds it", needed_by: "2030-01-15", parts: [ { name: "Bracket", link: link } ], submit: true) }
      summary = ->(requests) { requests.map { |one| [ one.status, one.purpose, one.print_parts.map { |part| part.slice(:name, :url, :quantity) }, one.events.map(&:action) ] } }
      assert_equal summary.call(by_page), summary.call(by_tool), name
      assert_equal (name == :guardian ? 0 : 1), by_tool.size, name

      print_request = open_print_request(@world)
      comments = -> { print_request.events.where(action: "commented", actor: person).count }
      as(person) { post comment_print_queue_request_path(print_request), params: { comment: "Hi" } }
      on_page = comments.call
      call_as(person, "comment_on_print_request", print_request_id: print_request.neat_id, comment: "Hi")
      assert_equal on_page, comments.call - on_page, name
      assert_equal (name == :guardian ? 0 : 1), on_page, name
    end
  end
end
