require "test_helper"
require "support/print_queue_world"

class PrintQueue::PrintersControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include PrintQueueWorld

  setup do
    host! "localhost"
    @world = build_print_queue_world
    @group = Printer.create!(name: "Big printer", model: "X1", bed_x: 250, bed_y: 210, bed_z: 220.5)
    @own = Printer.create!(name: "Desk printer", owner: @world.printer_a)
    @managers = [ @world.print_manager, @world.club_manager, @world.admin ]
    @print_team = [ @world.printer_a, @world.printer_b, @world.resin_printer ]
  end

  def as(person)
    sign_out :user
    sign_in person.user if person
  end

  test "the print team and its managers see printers, and nobody else" do
    with_print_queue(@world) do
      @world.people.each do |person|
        as person
        get print_queue_printers_path
        if person.in?(@print_team + @managers)
          assert_response :success, person.first_name
          assert_select "tbody tr", 2
          assert_select "a[href=?]", print_queue_report_path, person.in?(@managers) ? { minimum: 1 } : 0
          get print_queue_printer_path(@group)
          assert_response :success
          assert_select "dd", "250 × 210 × 220.5 mm"
          assert_select "a[href=?]", edit_print_queue_printer_path(@group), person.in?(@managers) ? { minimum: 1 } : 0
        else
          assert_redirected_to root_path
          get print_queue_printer_path(@own)
          assert_response :not_found
          get new_print_queue_printer_path
          assert_redirected_to root_path
        end
      end
      as nil
      get print_queue_printers_path
      assert_redirected_to new_user_session_path
    end
  end

  test "someone on the print team adds their own, whoever they say it belongs to" do
    with_print_queue(@world) do
      as @world.printer_b
      get new_print_queue_printer_path
      assert_select "select[name=?]", "printer[owner_id]", 0
      petg = PrintMaterial.find_by!(name: "PETG")
      post print_queue_printers_path, params: { printer: { name: "Attic printer", owner_id: "", taking_prints: "false", print_material_ids: [ "", petg.id ] } }
      printer = Printer.find_by!(name: "Attic printer")
      assert_redirected_to print_queue_printer_path(printer)
      assert_equal [ @world.printer_b, false, [ petg ] ], [ printer.owner, printer.taking_prints, printer.print_materials.to_a ]

      as @world.teammate
      assert_no_difference("Printer.count") { post print_queue_printers_path, params: { printer: { name: "Not mine" } } }
    end
  end

  test "managers add the group's, or one for someone on the print team" do
    with_print_queue(@world) do
      @managers.each do |person|
        as person
        post print_queue_printers_path, params: { printer: { name: "Added by #{person.first_name}", owner_id: "" } }
        assert Printer.find_by!(name: "Added by #{person.first_name}").group_owned?
      end
      post print_queue_printers_path, params: { printer: { name: "For B", owner_id: @world.printer_b.id } }
      assert_equal @world.printer_b, Printer.find_by!(name: "For B").owner
      assert_no_difference("Printer.count") { post print_queue_printers_path, params: { printer: { name: "For T", owner_id: @world.teammate.id } } }
      assert_equal "Choose someone on the print team.", flash[:alert]
    end
  end

  test "each looks after their own, and managers after all of them" do
    with_print_queue(@world) do
      (@world.people - @managers).each do |person|
        as person
        patch print_queue_printer_path(@group), params: { printer: { name: "Mine now", owner_id: person.id } }
        assert_equal [ "Big printer", nil ], @group.reload.values_at(:name, :owner_id)
        next if person == @world.printer_a

        delete print_queue_printer_path(@own)
        patch print_queue_printer_path(@own), params: { printer: { name: "Mine now" } }
        assert_equal "Desk printer", @own.reload.name
      end

      as @world.printer_a
      patch print_queue_printer_path(@own), params: { printer: { name: "Desk 2", owner_id: @world.printer_b.id } }
      assert_equal [ "Desk 2", @world.printer_a.id ], @own.reload.values_at(:name, :owner_id)
      as @world.print_manager
      patch print_queue_printer_path(@own), params: { printer: { owner_id: @world.printer_b.id } }
      assert_equal @world.printer_b, @own.reload.owner
    end
  end

  test "a mistake keeps what was typed and changes nothing" do
    with_print_queue(@world) do
      pla, petg = PrintMaterial.where(name: %w[PLA PETG]).order(name: :desc).to_a
      @own.print_materials << pla
      as @world.printer_a
      patch print_queue_printer_path(@own), params: { printer: { name: "", bed_x: "-1", print_material_ids: [ petg.id ] } }
      assert_response :unprocessable_content
      assert_select "input[type=checkbox][value=?][checked]", petg.id
      assert_equal [ "Desk printer", [ pla ] ], [ @own.reload.name, @own.print_materials.reload.to_a ]

      patch print_queue_printer_path(@own), params: { printer: { print_material_ids: [ petg.id ] } }
      assert_equal [ petg ], @own.print_materials.reload.to_a
    end
  end

  test "nozzles are saved with the printer, and shown on its page and in the list" do
    with_print_queue(@world) do
      stainless, hardened = PrintNozzleType.where(name: %w[Stainless Hardened]).order(:position).to_a
      as @world.printer_a
      get new_print_queue_printer_path
      assert_select "#printer_nozzles [data-print-queue-nozzles-target=list] input[inputmode=decimal]", 1, "one blank row"
      post print_queue_printers_path, params: { printer: { name: "Attic", default_nozzle: "b",
        nozzles: { a: { size: "0.2", print_nozzle_type_id: stainless.id }, b: { size: "0.4", print_nozzle_type_id: hardened.id }, new: { size: "", print_nozzle_type_id: "" } } } }
      attic = Printer.find_by!(name: "Attic")
      get print_queue_printer_path(attic)
      assert_select "dd", "0.4 mm hardened (default), 0.2 mm stainless"
      get print_queue_printers_path
      assert_select "td", "0.4 mm hardened (default), 0.2 mm stainless"

      # The default is removed, the other changes type and a third is added.
      small, large = attic.printer_nozzles.to_a
      patch print_queue_printer_path(attic), params: { printer: { default_nozzle: large.id, nozzles: {
        small.id => { size: "0.20", print_nozzle_type_id: "" }, large.id => { size: "0.4", print_nozzle_type_id: hardened.id, remove: "1" }, new: { size: "0.6" } } } }
      assert_equal [ [ 0.2, true, nil ], [ 0.6, false, nil ] ], attic.printer_nozzles.reload.map { |nozzle| [ nozzle.size.to_f, nozzle.default, nozzle.print_nozzle_type_id ] }

      patch print_queue_printer_path(attic, printer: { active: "0" })
      assert_equal 2, attic.printer_nozzles.reload.size, "not on that form"
      patch print_queue_printer_path(attic), params: { printer: { default_nozzle: "" } }
      assert_empty attic.printer_nozzles.reload
    end
  end

  test "a nozzle that's wrong saves nothing, and says so beside what was typed" do
    with_print_queue(@world) do
      nozzle = @own.printer_nozzles.create!(size: 0.4)
      as @world.printer_a
      patch print_queue_printer_path(@own), params: { printer: { name: "Desk 2", default_nozzle: "b", nozzles: {
        nozzle.id => { size: "0.6" }, a: { size: "wide" }, b: { size: "0.60" }, c: { size: "", print_nozzle_type_id: PrintNozzleType.first.id } } } }
      assert_response :unprocessable_content
      assert_equal [ "Size is not a number", "This size and type is here twice", "Give its size" ], css_select("#printer_nozzles .text-danger").map { |error| error.text.strip }
      assert_select "#printer_nozzles input[value=wide].is-invalid"
      typed = css_select("#printer_nozzles [data-print-queue-nozzles-target=list] [data-print-queue-nozzles-target=row]")
      assert_equal [ false, false, true, false, false ], typed.map { |row| row.at_css("input[type=radio]").key?("checked") }
      assert_equal [ "Desk printer", [ nozzle ] ], [ @own.reload.name, @own.printer_nozzles.to_a ]

      patch print_queue_printer_path(@own), params: { printer: { name: "", default_nozzle: "a", nozzles: { a: { size: "0.6" } } } }
      assert_response :unprocessable_content
      assert_equal [ nozzle ], @own.printer_nozzles.reload.to_a
    end
  end

  test "a nozzle typed in the blank row is still there when the refused page is sent again" do
    with_print_queue(@world) do
      hardened = PrintNozzleType.find_by!(name: "Hardened")
      as @world.printer_a
      # Refused for the nozzle, then for something else.
      [ [ "wide", "250" ], [ "0.4", "0" ] ].each_with_index do |(size, bed_x), index|
        name = "Attic #{index}"
        post print_queue_printers_path, params: { printer: { name: name, bed_x: bed_x, default_nozzle: "new",
          nozzles: { new: { size: size, print_nozzle_type_id: hardened.id } } } }
        assert_response :unprocessable_content
        ids = css_select("#printer_nozzles [data-print-queue-nozzles-target=list] [id]").map { |field| field["id"] }
        assert_equal ids.uniq, ids

        post print_queue_printers_path, params: sent_fields.map { |field, value|
          value = "0.4" if value == "wide"
          value = "250" if field == "printer[bed_x]"
          [ field, value ]
        }.then { |fields| URI.encode_www_form(fields) }
        printer = Printer.find_by!(name: name)
        assert_equal [ [ 0.4, hardened, true ] ], printer.printer_nozzles.map { |nozzle| [ nozzle.size.to_f, nozzle.print_nozzle_type, nozzle.default ] }
      end
    end
  end

  test "only whoever may edit the printer changes its nozzles" do
    with_print_queue(@world) do
      add = { printer: { default_nozzle: "a", nozzles: { a: { size: "0.6" } } } }
      [ @world.printer_b, @world.teammate, @world.guardian ].each do |person|
        as person
        patch print_queue_printer_path(@own), params: add
        assert_empty @own.printer_nozzles.reload, person.first_name
      end
      as @world.printer_a
      patch print_queue_printer_path(@group), params: add
      assert_empty @group.printer_nozzles.reload
      as @world.print_manager
      patch print_queue_printer_path(@own), params: add
      assert_equal 1, @own.printer_nozzles.reload.size
    end
  end

  test "more printers in the list don't take more queries" do
    with_print_queue(@world) do
      type = PrintNozzleType.first
      add = -> { Printer.create!(name: "Another").printer_nozzles.create!(size: 0.4, print_nozzle_type: type) }
      add.call
      as @world.print_manager
      get print_queue_printers_path
      few = queries_for { get print_queue_printers_path }
      3.times { add.call }
      assert_operator queries_for { get print_queue_printers_path }, :<=, few
    end
  end

  test "the queries on its page don't grow with its prints" do
    with_print_queue(@world) do
      add_some = lambda do
        3.times do
          prints = Array.new(2) { PrintQueue::Actions.take(open_print_request(@world), by: @world.printer_a, expected_on: Date.current, printer: @group).first }
          PrintQueue::Actions.start(prints.first, by: @world.printer_a)
          PrintQueue::Actions.printed(prints.last, by: @world.printer_a)
        end
      end
      as @world.print_manager
      add_some.call
      get print_queue_printer_path(@group)
      few = queries_for { get print_queue_printer_path(@group) }
      add_some.call
      assert_equal few, queries_for { get print_queue_printer_path(@group) }
      assert_select "#on_it_now .list-group-item", 6
      assert_select "#printed_on_it tbody tr", 6
    end
  end

  test "its page shows what's on it and what it has printed, and it's retired rather than deleted" do
    with_print_queue(@world) do
      done = PrintQueue::Actions.take(open_print_request(@world, title: "Finished one"), by: @world.printer_a, expected_on: Date.current, printer: @group).first
      PrintQueue::Actions.printed(done, by: @world.printer_a)
      now = PrintQueue::Actions.take(open_print_request(@world, title: "Current one"), by: @world.printer_a, expected_on: Date.current, printer: @group).first
      PrintQueue::Actions.start(now, by: @world.printer_a)

      as @world.print_manager
      get print_queue_printer_path(@group)
      assert_select "#on_it_now", /Current one/
      assert_select "#printed_on_it", /Finished one/
      assert_no_difference("Printer.count") { delete print_queue_printer_path(@group) }
      assert_match(/Retire it instead/, flash[:alert])

      get print_queue_printer_path(@group)
      assert_select "form[data-turbo-confirm=?]", "Retire Big printer? It can't be chosen for new prints. Its past prints are kept."
      patch print_queue_printer_path(@group, printer: { active: "0" })
      get print_queue_printer_path(@group)
      assert_select "form[data-turbo-confirm=?]", "Restore Big printer? It can be chosen for new prints again."
      get print_queue_printers_path
      assert_select "tbody tr", 1
      get print_queue_printers_path(status: "retired")
      assert_select "tbody tr", /Big printer.*Retired/m
      assert_difference("Printer.count", -1) { delete print_queue_printer_path(@own) }
    end
  end

  private

  # The printer form's fields as a browser would send them, in order.
  def sent_fields
    form = css_select("form").find { |one| one.at_css("#printer_nozzles") }
    form.css("template").each(&:remove)
    form.css("input[name], select[name], textarea[name]").filter_map do |field|
      next if field["type"].in?(%w[checkbox radio]) && !field.key?("checked")

      value = case field.name
      when "select" then (field.at_css("option[selected]") || field.at_css("option"))["value"]
      when "textarea" then field.text
      else field["value"]
      end
      [ field["name"], value.to_s ]
    end
  end
end
