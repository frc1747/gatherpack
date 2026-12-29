require "test_helper"
require "csv"
require "support/print_queue_world"

class PrintQueue::ReportsControllerTest < ActionDispatch::IntegrationTest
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

  # A print of one part that came out, with its filament.
  def printed(by: @world.printer_a, material: "PETG", quantity: 1, **details)
    print_request = open_print_request(@world, parts: [ { name: "Bracket", quantity: quantity, print_material_id: PrintMaterial.find_by(name: material)&.id } ])
    print = PrintQueue::Actions.take(print_request, by: by, expected_on: Date.current).first
    PrintQueue::Actions.printed(print, by: by, **details)
  end

  test "managers and admins see the report, and nobody else" do
    with_print_queue(@world) do
      managers = [ @world.print_manager, @world.club_manager, @world.admin ]
      @world.people.each do |person|
        as person
        %i[html csv].each do |format|
          get print_queue_report_path(format: format)
          person.in?(managers) ? assert_response(:success) : assert_redirected_to(root_path)
        end
      end
      as nil
      get print_queue_report_path
      assert_redirected_to new_user_session_path
    end
  end

  test "it totals by person, material and whose filament, and counts prints without a weight apart" do
    with_print_queue(@world) do
      printed(grams: "10.5", filament_owner: "own")
      printed(grams: "4.5", filament_owner: "own", quantity: 5)
      printed(filament_owner: "own")
      printed(grams: "7", filament_owner: "group")
      printed(by: @world.printer_b, material: nil)
      # Failed, but its filament was weighed; and one that never started.
      printed(by: @world.printer_b, material: nil, good: 0, rest: :queue, grams: "3")
      print_at(@world, :taken)

      as @world.print_manager
      get print_queue_report_path(format: :csv)
      assert_equal [
        PrintQueue::FilamentReport::COLUMNS.keys,
        [ "Printera Example", "PETG", "The group's", "1", "7.0", "0" ],
        [ "Printera Example", "PETG", "Their own", "3", "15.0", "1" ],
        [ "Printerb Example", "Not said", "Not said", "2", "3.0", "1" ],
        [ "Total", nil, nil, "6", "25.0", "2" ]
      ], CSV.parse(response.body)
      # The page's heading filters and sort come along.
      get print_queue_report_path(format: :csv, tf: { "Material" => "PETG" }, tf_sort: "Grams", tf_dir: "desc")
      assert_equal [ [ "Their own", "15.0" ], [ "The group's", "7.0" ], [ nil, "22.0" ] ], CSV.parse(response.body).drop(1).map { |row| row.values_at(2, 4) }
      get print_queue_report_path
      assert_select "p", /2 prints without a weight/
      assert_select "tbody tr", 3
      # A cell for each heading, so hiding a column keeps the totals in line.
      assert_select "thead th", 6
      assert_select "tfoot td", 6
    end
  end

  test "a problem with some of a print doesn't count it twice" do
    with_print_queue(@world) do
      print = printed(quantity: 3, grams: "30")
      PrintQueue::Actions.drop_off(print, by: @world.printer_a, place: print_shelf)
      PrintQueue::Actions.problem(print, by: @world.requester, comment: "Cracked", quantity: 1)

      report = PrintQueue::FilamentReport.new
      assert_equal [ 1, 30, 0 ], [ report.total_prints, report.total_grams, report.unweighed ]
    end
  end

  test "each attempt's filament stays on the day it was recorded" do
    with_print_queue(@world) do
      first, second = Date.new(2026, 3, 10), Date.new(2026, 3, 20)
      on = ->(day, &block) { travel_to(day.in_time_zone + 12.hours, &block) }
      totals = ->(day) { PrintQueue::FilamentReport.new(from: day, to: day).rows.map { |row| [ row.prints, row.grams, row.filament_owner ] } }
      print = on.call(first) { printed(good: 0, rest: :again, grams: "50", filament_owner: "group") }
      on.call(second) do
        PrintQueue::Actions.change_expected(print, by: @world.printer_a, on: Date.new(2026, 3, 25))
        PrintQueue::Actions.printed(print, by: @world.printer_a, grams: "20.5", filament_owner: "own")
      end

      assert_equal [ [ 1, 50, "The group's" ] ], totals.call(first)
      assert_equal [ [ 1, 20.5.to_d, "Their own" ] ], totals.call(second)
      assert_equal 70.5.to_d, print.reload.grams
    end
  end

  test "both days count, and a day that isn't one is the last year" do
    with_print_queue(@world) do
      travel_to(Time.zone.local(2026, 3, 10, 23, 30)) { printed(grams: "5") }
      as @world.admin
      travel_to(Time.zone.local(2026, 6, 1, 12)) do
        { [ "2026-03-10", "2026-03-10" ] => 1, [ "2026-03-11", "2026-04-01" ] => 0, [ "2026-03-01", "2026-03-09" ] => 0, [ "2026-04-01", "2026-03-01" ] => 1, [ "soon", nil ] => 1 }.each do |(from, to), count|
          get print_queue_report_path(from: from, to: to)
          assert_select "tbody tr", count, "#{from} to #{to}"
        end
      end
    end
  end

  test "names that look like formulas are quoted in the CSV" do
    with_print_queue(@world) do
      @world.printer_a.update_columns(display_name: "=1+1")
      printed(grams: "1")
      assert_match(/^'=1\+1,/, PrintQueue::FilamentReport.new.to_csv)
    end
  end
end
