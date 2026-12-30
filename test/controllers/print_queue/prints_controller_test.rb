require "test_helper"
require "support/print_queue_world"

class PrintQueue::PrintsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include PrintQueueWorld

  setup do
    host! "localhost"
    @world = build_print_queue_world
  end

  def as(person)
    sign_out :user
    sign_in person.user if person
  end

  def take(print_request, **params)
    post print_queue_prints_path, params: { print_request_id: print_request.id, expected_on: Date.tomorrow.iso8601 }.merge(params)
  end

  # Posts the step as each person who may not make it, and checks nothing
  # changed. Someone who can't see the print isn't told it exists.
  def assert_only(allowed, print, step, **params)
    before = print.reload.attributes
    (@world.people - allowed).each do |person|
      as person
      post public_send(:"#{step}_print_queue_print_path", print), params: params
      if person == @world.guardian
        assert_response :not_found
      else
        assert_response :redirect, person.first_name
        assert flash[:alert].present?, "#{person.first_name} should be refused #{step}"
      end
      assert_equal before, print.reload.attributes, "#{person.first_name} changed the print with #{step}"
    end
    as nil
    post public_send(:"#{step}_print_queue_print_path", print), params: params
    assert_redirected_to new_user_session_path
    assert_equal before, print.reload.attributes
  end

  test "To print opens for the print team and its managers only" do
    with_print_queue(@world) do
      open_print_request(@world)
      printers = [ @world.printer_a, @world.printer_b, @world.resin_printer, @world.print_manager ]
      managers = [ @world.admin, @world.club_manager ]
      @world.people.each do |person|
        as person
        get print_queue_prints_path
        if person.in?(printers + managers)
          assert_response :success, person.first_name
          assert_select "#waiting_requests tbody tr:not([data-row-details])", 1
          # Managing the queue isn't printing.
          assert_select "form[action=?]", print_queue_prints_path, person.in?(printers) ? 1 : 0
        else
          assert_redirected_to root_path, person.first_name
        end
      end
      as nil
      get print_queue_prints_path
      assert_redirected_to new_user_session_path
    end
  end

  test "To print is turned away while the feature is off, and says when nobody prints yet" do
    with_print_queue(@world, feature_print_queue: "false") do
      as @world.printer_a
      get print_queue_prints_path
      assert_redirected_to root_path
    end
    with_print_queue(@world, prints_team: "") do
      as @world.admin
      get print_queue_prints_path
      assert_response :success
      assert_select ".alert", /Choose who prints first/
      assert_select ".alert a[href=?]", print_queue_settings_path
      as @world.printer_a
      get print_queue_prints_path
      assert_redirected_to root_path
    end
  end

  test "the queue is in order and says what each request needs" do
    with_print_queue(@world) do
      petg = PrintMaterial.find_by!(name: "PETG")
      strong = PrintStrength.find_by!(name: "Strong")
      open_print_request(@world, title: "Later")
      open_print_request(@world, title: "Soon", needed_by: 2.days.from_now.to_date)
      first = open_print_request(@world, title: "Urgent",
        parts: [ { name: "Clamp", quantity: 4, print_material_id: petg.id, print_strength_id: strong.id, walls: 8, must_fit: "The bore" } ])
      PrintQueue::Actions.set_do_first(first, by: @world.print_manager)

      as @world.printer_a
      get print_queue_prints_path
      titles = css_select("#waiting_requests .print-queue-name a").map(&:text)
      assert_equal %w[Urgent Soon Later], titles
      assert_select "##{ActionView::RecordIdentifier.dom_id(first)}", /PETG.*Yes/m
      assert_select "##{ActionView::RecordIdentifier.dom_id(first, :details)}" do
        assert_select "td", /4 × Clamp.*Material: PETG · Color: any · How strong: Strong \(0.2 mm layers, 8 walls, 40% infill\).*The bore/m
        assert_select "a[href=?]", print_queue_file_path(first.print_parts.first.current_file)
      end
    end
  end

  test "the material filter keeps requests with something left in it" do
    with_print_queue(@world) do
      petg, pla = PrintMaterial.where(name: %w[PETG PLA]).order(:name).to_a
      open_print_request(@world, title: "Petg one", parts: [ { name: "A", print_material_id: petg.id } ])
      open_print_request(@world, title: "Pla one", parts: [ { name: "B", print_material_id: pla.id } ])
      open_print_request(@world, title: "Any one")

      as @world.printer_a
      { petg.id => "Petg one", pla.id => "Pla one", "none" => "Any one" }.each do |material, title|
        get print_queue_prints_path(material_id: material)
        assert_select "#waiting_requests tbody tr:not([data-row-details])", 1
        assert_select "#waiting_requests tbody tr:not([data-row-details])", /#{title}/
      end
      get print_queue_prints_path(material_id: "nonsense")
      assert_select "#waiting_requests tbody tr:not([data-row-details])", 3
    end
  end

  test "a filter with nothing left in it shows everything again" do
    with_print_queue(@world) do
      petg = PrintMaterial.find_by!(name: "PETG")
      open_print_request(@world, title: "Petg one", parts: [ { name: "A", print_material_id: petg.id } ])
      last = open_print_request(@world, title: "Any one")
      as @world.printer_a
      get print_queue_prints_path(material_id: "none")
      assert_select "#waiting_requests tbody tr:not([data-row-details])", 1

      take(last)
      get print_queue_prints_path(material_id: "none")
      assert_select "select[name=material_id] option[selected]", 0
      assert_select "#waiting_requests tbody tr:not([data-row-details])", /Petg one/
    end
  end

  test "only managers see prints others have, and the queries don't grow with the queue" do
    with_print_queue(@world) do
      print = print_at(@world, :printing, by: @world.printer_b)
      [ @world.print_manager, @world.club_manager, @world.admin ].each do |person|
        as person
        get print_queue_prints_path
        assert_select "#others_prints form[action=?]", give_back_print_queue_print_path(print), 1
        assert_select "#others_prints form[action=?]", printed_print_queue_print_path(print), 0
      end

      as @world.printer_a
      get print_queue_prints_path
      assert_select "#others_prints", 0

      add_some = -> { 3.times { print_at(@world, :taken); open_print_request(@world) } }
      add_some.call
      few = queries_for { get print_queue_prints_path }
      add_some.call
      assert_equal few, queries_for { get print_queue_prints_path }
    end
  end

  test "the print team takes, and nobody else" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      [ @world.requester, @world.teammate, @world.club_manager, @world.admin, @world.guardian, nil ].each do |person|
        as person
        assert_no_difference("PrintJob.count") { take(print_request) }
        assert_response :redirect
      end

      as @world.resin_printer
      assert_difference("PrintJob.count", 1) { take(print_request) }
      assert_redirected_to print_queue_prints_path
      assert_equal "You took 1 × Bracket.", flash[:notice]
      print = print_request.print_jobs.first
      assert_equal [ @world.resin_printer, 1, Date.tomorrow, nil ], [ print.person, print.quantity, print.expected_on, print.printer ]
    end
  end

  test "taking some leaves the rest, and too many says what's left" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "Gear", quantity: 5 }, { name: "Shaft", quantity: 2 } ])
      gear, shaft = print_request.print_parts.to_a

      as @world.printer_a
      take(print_request, parts: { gear.id => "3", shaft.id => "0" })
      assert_equal [ 2, 2 ], [ gear.reload.still_to_print, shaft.reload.still_to_print ]

      as @world.printer_b
      take(print_request, parts: { gear.id => "5", shaft.id => "2" })
      assert_equal "Someone just took this. Still to print: 2 × Gear and 2 × Shaft.", flash[:alert]
      assert_equal [ 2, 2 ], [ gear.reload.still_to_print, shaft.reload.still_to_print ]

      take(print_request, parts: { gear.id => "0", shaft.id => "0" })
      assert_equal "Choose how many to take.", flash[:alert]
      take(print_request, parts: { gear.id => "2", shaft.id => "2" })
      take(print_request)
      assert_equal "Someone just took this. Nothing is left to take.", flash[:alert]
    end
  end

  test "the day and the printer are checked" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      own = Printer.create!(name: "Desk printer", owner: @world.printer_a)
      others = Printer.create!(name: "Garage printer", owner: @world.printer_b)

      as @world.printer_a
      take(print_request, expected_on: nil)
      assert_equal "Say when it will be ready.", flash[:alert]
      take(print_request, expected_on: Date.yesterday.iso8601)
      assert_equal "Choose today or a later day.", flash[:alert]
      take(print_request, printer_id: others.id)
      assert_match(/Choose one of your own printers/, flash[:alert])
      take(print_request, printer_id: SecureRandom.uuid)
      assert_match(/Choose one of your own printers/, flash[:alert])

      take(print_request, expected_on: 9.days.from_now.to_date.iso8601, printer_id: own.id)
      assert_equal [ 9.days.from_now.to_date, own ], print_request.print_jobs.first.then { |print| [ print.expected_on, print.printer ] }
    end
  end

  test "Take offers your own printer first and says when one is busy" do
    with_print_queue(@world) do
      group = Printer.create!(name: "Big printer")
      own = Printer.create!(name: "Desk printer", owner: @world.printer_a)
      Printer.create!(name: "Garage printer", owner: @world.printer_b)
      Printer.create!(name: "Broken printer", taking_prints: false)
      print = PrintQueue::Actions.take(open_print_request(@world), by: @world.printer_b, expected_on: Date.tomorrow, printer: group).first
      PrintQueue::Actions.start(print, by: @world.printer_b)
      open_print_request(@world)

      as @world.printer_a
      get print_queue_prints_path
      assert_equal [ "Not sure yet", "Desk printer", "Big printer" ],
        css_select("select[name=printer_id] option").map { |option| option.text.strip.presence || option["label"] }
      assert_select ".form-text", "Big printer: Printerb Example's print is on it, due tomorrow."
      assert_select "select[name=printer_id] option[selected][value=?]", own.id
    end
  end

  test "start, printed and a new date are for whoever has the print" do
    with_print_queue(@world) do
      print = print_at(@world, :taken)
      assert_only([ @world.printer_a ], print, :start)
      assert_only([ @world.printer_a ], print, :printed)
      assert_only([ @world.printer_a ], print, :expected, expected_on: 3.days.from_now.to_date.iso8601)

      as @world.printer_a
      post expected_print_queue_print_path(print), params: { expected_on: 3.days.from_now.to_date.iso8601 }
      assert_equal 3.days.from_now.to_date, print.reload.expected_on
      post start_print_queue_print_path(print), params: { filament_owner: "own" }
      assert print.reload.printing?
      post start_print_queue_print_path(print)
      assert_equal "This print was already started.", flash[:alert]
      post printed_print_queue_print_path(print), params: { good: "1", grams: "12.5" }
      assert_equal [ "printed", 12.5.to_d, "own" ], print.reload.values_at(:status, :grams, :filament_owner)
      assert_equal "Marked 1 × Bracket as printed.", flash[:notice]
    end
  end

  test "printed with fewer good asks about the rest" do
    with_print_queue(@world) do
      print = print_at(@world, :printing, quantity: 3)
      as @world.printer_a
      post printed_print_queue_print_path(print), params: { good: "2" }
      assert_equal "Say what happens to the rest.", flash[:alert]
      post printed_print_queue_print_path(print), params: { good: "2", rest: "again" }
      assert_equal [ [ "printed", 2 ], [ "taken", 1 ] ], print.print_part.print_jobs.reload.map { |own| [ own.status, own.quantity ] }.sort

      again = print.print_part.print_jobs.find(&:taken?)
      post printed_print_queue_print_path(again), params: { good: "0", rest: "queue" }
      assert again.reload.given_back?
      assert_equal "1 × Bracket went back in the queue.", flash[:notice]
      assert_equal 1, print.print_part.reload.still_to_print
    end
  end

  test "dropped off by whoever has it or a manager, at a place" do
    with_print_queue(@world) do
      managers = [ @world.print_manager, @world.club_manager, @world.admin ]
      print = print_at(@world, :printed)
      assert_only([ @world.printer_a, *managers ], print, :drop_off, pickup_place_id: print_shelf.id)

      as @world.printer_a
      post drop_off_print_queue_print_path(print)
      assert_equal "Say where you left it.", flash[:alert]
      post drop_off_print_queue_print_path(print), params: { pickup_place_id: print_shelf.id }
      assert_equal [ "ready", print_shelf.id ], print.reload.values_at(:status, :pickup_place_id)

      as @world.print_manager
      handed = print_at(@world, :printed)
      post drop_off_print_queue_print_path(handed), params: { pickup_place_id: handed_over_place.id }
      assert handed.reload.collected?
      assert handed.print_part.print_request.done?
    end
  end

  test "given back by whoever has it, or put back by a manager" do
    with_print_queue(@world) do
      managers = [ @world.print_manager, @world.club_manager, @world.admin ]
      print = print_at(@world, :printing)
      assert_only([ @world.printer_a, *managers ], print, :give_back)

      as @world.club_manager
      post give_back_print_queue_print_path(print), params: { comment: "Away this week" }
      assert print.reload.given_back?
      event = print.print_part.print_request.events.last
      assert_equal [ "given_back", @world.club_manager, "Away this week" ], [ event.action, event.actor, event.comment ]

      mine = print_at(@world, :taken)
      as @world.printer_a
      post give_back_print_queue_print_path(mine)
      assert mine.reload.given_back?
      post give_back_print_queue_print_path(print_at(@world, :ready))
      assert_equal "Only a print that isn't finished can go back in the queue.", flash[:alert]
    end
  end

  test "the requester and followers collect, and report a problem" do
    with_print_queue(@world) do
      print = print_at(@world, :ready, quantity: 2)
      print_request = print.print_part.print_request
      PrintQueue::Actions.follow(print_request, by: @world.follower)
      receivers = [ @world.requester, @world.follower ]
      assert_only(receivers, print, :collect)
      assert_only(receivers, print, :problem, comment: "Too small", fix: "again")

      as @world.follower
      post collect_print_queue_prints_path, params: { ids: [ print.id ] }
      assert_redirected_to print_queue_request_path(print_request)
      assert print.reload.collected?
      assert print_request.reload.done?

      as @world.requester
      post problem_print_queue_print_path(print), params: { quantity: "1", comment: "", fix: "design" }
      assert_equal "Say what's wrong.", flash[:alert]
      post problem_print_queue_print_path(print), params: { quantity: "1", comment: "Too small", fix: "design" },
        headers: { "Referer" => print_queue_request_url(print_request) }
      assert_redirected_to print_queue_request_url(print_request)
      assert print_request.reload.open?
      part = print.print_part.reload
      assert_equal [ true, 1 ], [ part.waiting_for_file?, part.still_to_print ]
    end
  end

  test "a problem says what's needed to print it again" do
    with_print_queue(@world) do
      print = print_at(@world, :collected)
      as @world.requester
      post problem_print_queue_print_path(print), params: { comment: "Cracked", fix: "again" }
      assert_equal "Problem reported. It's back in the queue.", flash[:notice]

      cleared = print_at(@world, :collected)
      cleared.print_part.current_file.file.purge
      post problem_print_queue_print_path(cleared), params: { comment: "Cracked", fix: "again" }
      assert cleared.print_part.reload.waiting_for_file?
      assert_equal "Problem reported. Upload a file for it, so it can be printed again.", flash[:notice]
    end
  end

  test "several move on together, or none do" do
    with_print_queue(@world) do
      first = print_at(@world, :taken)
      second = print_at(@world, :taken)
      started = print_at(@world, :printing, print_request: open_print_request(@world, parts: [ { name: "Gear" } ]))
      as @world.printer_a

      post start_print_queue_prints_path, params: { ids: [ first.id, started.id ] }
      assert_equal "Nothing was changed. 1 × Gear can't be started now.", flash[:alert]
      assert first.reload.taken?

      post start_print_queue_prints_path, params: { ids: [ first.id, second.id ] }
      assert_equal [ true, true ], [ first, second ].map { |print| print.reload.printing? }
      all = [ first, second, started ]
      post printed_print_queue_prints_path, params: { ids: all.map(&:id) }
      assert all.all? { |print| print.reload.printed? }
      post drop_off_print_queue_prints_path, params: { ids: all.map(&:id), pickup_place_id: print_shelf.id }
      assert all.all? { |print| print.reload.ready? }

      post start_print_queue_prints_path
      assert_equal "Tick at least one print.", flash[:alert]
    end
  end

  test "someone else's print can't be moved along with your own" do
    with_print_queue(@world) do
      mine = print_at(@world, :taken)
      other = print_at(@world, :taken, by: @world.printer_b)
      as @world.printer_a
      post start_print_queue_prints_path, params: { ids: [ mine.id, other.id ] }
      assert_match(/Nothing was changed/, flash[:alert])
      assert_equal [ true, true ], [ mine, other ].map { |print| print.reload.taken? }
    end
  end

  test "someone who left the print team can still hand over what they printed" do
    with_print_queue(@world) do
      print = print_at(@world, :printed)
      leave_team(@world.printer_a, @world.printing)
      as @world.printer_a
      get print_queue_prints_path
      assert_response :success
      assert_select "#my_prints .list-group-item", 1
      assert_select "#waiting_requests", 0
      post drop_off_print_queue_print_path(print), params: { pickup_place_id: print_shelf.id }
      assert print.reload.ready?
      get print_queue_prints_path
      assert_redirected_to root_path
    end
  end

  test "handing over the last print after leaving ends on a page that opens" do
    with_print_queue(@world) do
      dropped = print_at(@world, :printed)
      leave_team(@world.printer_a, @world.printing)
      as @world.printer_a
      back = { "Referer" => print_queue_prints_url }
      post drop_off_print_queue_print_path(dropped), params: { pickup_place_id: print_shelf.id }, headers: back
      assert_redirected_to root_path
      assert_equal "Dropped off 1 × Bracket: Print shelf.", flash[:notice]

      # An old tab still sends To print as the page it came from.
      get print_queue_prints_path, headers: back
      assert_redirected_to root_path

      # Someone who can still ask goes to their requests.
      join_team(@world.printer_b, @world.robotics)
      started = print_at(@world, :printing, by: @world.printer_b)
      leave_team(@world.printer_b, @world.printing)
      as @world.printer_b
      post give_back_print_queue_print_path(started), headers: back
      assert_redirected_to print_queue_requests_path
      assert_equal "1 × Bracket went back in the queue.", flash[:notice]
    end
  end

  test "Take doesn't start on a printer of yours that isn't taking prints" do
    with_print_queue(@world) do
      broken = Printer.create!(name: "A broken", owner: @world.printer_a, taking_prints: false)
      open_print_request(@world)
      as @world.printer_a
      get print_queue_prints_path
      assert_select "select[name=printer_id] option[value=?]", broken.id
      assert_select "select[name=printer_id] option[selected]", 0

      good = Printer.create!(name: "B good", owner: @world.printer_a)
      get print_queue_prints_path
      assert_select "select[name=printer_id] option[selected]", 1
      assert_select "select[name=printer_id] option[selected][value=?]", good.id
    end
  end

  test "To print says when it's due and whether it's ASAP" do
    with_print_queue(@world) do
      print_at(@world, :taken, asap: true, needed_by: Date.tomorrow)
      open_print_request(@world, asap: true, needed_by: Date.tomorrow)
      open_print_request(@world).update_columns(needed_by: nil)
      as @world.printer_a
      get print_queue_prints_path
      assert_select "#my_prints", /Due by tomorrow\s+ASAP/
      assert_select "#waiting_requests td[data-filter-value=Yes]", "Yes", 1
      assert_select "#waiting_requests", /No due date/
    end
  end

  test "a print from an old version says so" do
    with_print_queue(@world) do
      print = print_at(@world, :printing)
      PrintQueue::Actions.replace_file(print.print_part, print_upload("cube.3mf"), by: @world.requester)
      as @world.printer_a
      get print_queue_prints_path
      assert_select "#my_prints", /Made from version 1. Version 2 is newer./
    end
  end
end
