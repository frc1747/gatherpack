require "test_helper"
require "support/print_queue_world"

class PrintQueue::PrintersControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include PrintQueueWorld

  setup do
    host! "localhost"
    @world = build_print_queue_world
    @group = Printer.create!(name: "Big printer", model: "X1", bed_x: 250, bed_y: 210, bed_z: 220.5, nozzle: 0.4)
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
end
