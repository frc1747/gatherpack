require "test_helper"
require "support/print_queue_world"
require Rails.root.join("db/migrate/20261229220000_add_filament_to_print_jobs").to_s

# What a print is printed with: said at Start, weighed at Printed, and read
# by the filament report.
class PrintQueue::FilamentTest < ActiveSupport::TestCase
  include PrintQueueWorld

  setup do
    @world = build_print_queue_world
    @actions = PrintQueue::Actions
    @pla, @petg = %w[PLA PETG].map { |name| PrintMaterial.find_by!(name: name) }
    @black, @red = %w[Black Red].map { |name| PrintColor.find_by!(name: name) }
  end

  test "asked for PLA and printed in PETG: the print, the timeline and the report say PETG, the part still PLA" do
    with_print_queue(@world) do
      print = taken(print_material_id: @pla.id, print_color_id: @black.id)
      start(print, material: @petg.id, grams: "12.34", filament_owner: "own")
      assert_equal [ @petg, nil, @black, 12.3.to_d, "own", nil ],
        [ print.print_material, print.print_color, print.color_used, print.planned_grams, print.filament_owner, print.grams ]
      event = events(print, "started").last
      assert_equal [ @petg.id, "PETG", %w[PETG Black], 12.3, "own" ], event.field_changes.values_at("material_id", "material", "printed_in", "grams", "filament_owner")

      printed(print)
      assert_equal [ 12.3.to_d, @pla ], [ print.grams, print.print_part.reload.print_material ]
      assert_equal [ [ "PETG", "Their own", 1, 12.3 ] ], report
      assert_nil events(print, "printed").last.field_changes["printed_in"], "said once, at Start"
    end
  end

  test "as asked, or where nothing was asked, isn't a difference, and says nothing in the report but what's known" do
    with_print_queue(@world) do
      asked = taken(print_material_id: @pla.id)
      start(asked, material: @pla, color: @red)
      unsure = taken
      start(unsure, material: @petg)
      plain = taken(print_material_id: @pla.id)
      start(plain)
      assert [ asked, unsure, plain ].none? { |print| events(print, "started").last.field_changes.key?("printed_in") }
      assert_equal [ @pla, nil ], [ plain.material_used, plain.print_material ]

      [ asked, unsure, plain ].each { |print| printed(print) }
      assert_equal [ [ "PETG", "Not said", 1, 0 ], [ "PLA", "Not said", 2, 0 ] ], report
    end
  end

  test "planned grams count unless corrected, and an emptied box counts none" do
    with_print_queue(@world) do
      { {} => 20, { grams: "7.5" } => 7.5, { grams: "0" } => 0, { grams: "" } => nil, { grams: nil } => nil }.each do |sent, counted|
        print = taken
        start(print, grams: "20")
        printed(print, **sent)
        assert_equal [ counted, counted ], [ print.grams&.to_f, events(print, "printed").last.field_changes["grams"] ], sent.inspect
      end
      print = taken
      printed(print)
      assert_nil print.grams
    end
  end

  test "printing the rest again asks again at the next Start" do
    with_print_queue(@world) do
      print = taken(quantity: 3, print_material_id: @pla.id)
      start(print, material: @petg, color: @red, grams: "30", filament_owner: "group")
      printed(print, good: 2, rest: :again, grams: "25")
      again = print.print_part.print_jobs.reload.find(&:taken?)
      assert_equal [ 1, nil, nil, nil ], [ again.quantity, again.planned_grams, again.print_material, again.print_color ]
      assert_equal [ @petg, 25 ], [ print.print_material, print.grams.to_i ]

      # None came out: the same print starts over, and each try is counted in what it used.
      start(again, material: @petg, grams: "10")
      printed(again, good: 0, rest: :again)
      assert_equal [ "taken", nil, nil, nil, nil, 10 ],
        [ again.status, again.planned_grams, again.print_material, again.print_color, again.filament_owner, again.grams.to_i ]
      start(again, material: @pla, grams: "11")
      printed(again)
      assert_equal 21, again.grams.to_i
      assert_equal [ [ "PETG", "Not said", 1, 10 ], [ "PETG", "The group's", 1, 25 ], [ "PLA", "Not said", 1, 11 ] ], report
    end
  end

  test "a retry says again whose filament it is, and a blank means not said" do
    with_print_queue(@world) do
      print = taken
      start(print, material: @petg, grams: "10", filament_owner: "group")
      printed(print, good: 0, rest: :again)
      assert_equal "group", events(print, "printed").last.field_changes["filament_owner"], "the failed try keeps its own"
      start(print, material: @petg, grams: "20", filament_owner: "")
      printed(print)
      assert_nil print.filament_owner
      assert_equal [ [ "PETG", "Not said", 1, 20 ], [ "PETG", "The group's", 1, 10 ] ], report
    end
  end

  test "Printed leaves what was said at Start alone" do
    with_print_queue(@world) do
      print = taken
      start(print, material: @petg, color: @red, filament_owner: "own")
      printed(print, material: @pla.id, color: @black.id, filament_owner: "group")
      assert_equal [ @petg, @red, "own" ], [ print.print_material, print.print_color, print.filament_owner ]
      assert_equal [ "PETG", "Red", "own" ], events(print, "printed").last.field_changes.values_at("material", "color", "filament_owner")
      # Nor does it fill in what Start left out.
      unsaid = taken
      start(unsaid)
      printed(unsaid, material: @pla.id, filament_owner: "group")
      assert_equal [ nil, nil ], [ unsaid.print_material, unsaid.filament_owner ]
    end
  end

  %w[delete merge].each do |how|
    test "an earlier try keeps its own filament after a #{how}" do
      with_print_queue(@world) do
        old = PrintMaterial.create!(name: "Old PETG")
        print = taken
        start(print, material: old, grams: "10")
        printed(print, good: 0, rest: :again)
        start(print, material: @pla, grams: "20")
        gone = PrintMaterial.find(old.id)
        how == "merge" ? gone.merge_into!(@petg) : gone.destroy!
        assert_equal [ [ "Old PETG", "Not said", 1, 10 ] ], report, "started again"

        printed(print)
        assert_equal [ [ "Old PETG", "Not said", 1, 10 ], [ "PLA", "Not said", 1, 20 ] ], report
        # The latest try goes along with a merge.
        PrintMaterial.find(@pla.id).merge_into!(@petg)
        assert_equal [ [ "Old PETG", "Not said", 1, 10 ], [ "PETG", "Not said", 1, 20 ] ], report
      end
    end
  end

  test "put back in the queue clears what was planned, whoever does it" do
    with_print_queue(@world) do
      failed = started
      printed(failed, good: 0, rest: :queue, grams: "3")
      given = started
      @actions.give_back(given, by: @world.printer_a)
      stopped = started
      @actions.cancel(stopped.print_part.print_request, by: @world.requester)
      assert_equal [ [ "given_back", nil ] ] * 3, [ failed, given, stopped ].map { |print| print.reload.values_at(:status, :planned_grams) }
      assert_equal [ [ "PETG", "Not said", 1, 3 ] ], report
    end
  end

  test "Start skipped: Printed says it all, and tells the timeline what differs" do
    with_print_queue(@world) do
      print = taken(print_material_id: @pla.id)
      printed(print, material: @petg.id, color: @red.id, grams: "9", filament_owner: "group")
      assert_equal [ @petg, @red, "group", 9 ], [ print.print_material, print.print_color, print.filament_owner, print.grams.to_i ]
      assert_equal %w[PETG Red], events(print, "printed").last.field_changes["printed_in"]
      assert_equal [ [ "PETG", "The group's", 1, 9 ] ], report
    end
  end

  test "only what's on the list, or the retired one that was asked for" do
    with_print_queue(@world) do
      asked = taken(print_material_id: @pla.id, print_color_id: @red.id)
      other = taken
      [ @pla, @red ].each(&:retire!)
      [ { material: @pla.id }, { material: SecureRandom.uuid }, { material: "x" }, { material: @red.id } ].each do |wrong|
        assert_refused("Choose a filament from the list.") { start(other, **wrong) }
      end
      assert_refused("Choose a color from the list.") { start(other, color: @red.id) }
      assert_refused("Choose a color from the list.") { printed(other, color: @red.id) }
      [ "heavy", "-1", "NaN" ].each { |grams| assert_refused(/Grams must be a number/) { start(other, grams: grams) } }
      assert_refused { start(other, grams: "1000000") }
      assert_refused { start(other, filament_owner: "nobody") }
      assert other.reload.taken?
      start(asked, material: @pla.id, color: @red.id)
      assert_equal [ @pla, @red ], [ asked.print_material, asked.print_color ]
    end
  end

  test "a filament or color a print was made in can't be deleted, only retired or merged" do
    with_print_queue(@world) do
      print = taken
      start(print, material: @petg, color: @red, grams: "5")
      printed(print)
      [ @petg, @red ].each do |row|
        assert row.in_use?
        assert_not row.destroy
      end
      PrintMaterial.find(@petg.id).merge_into!(@pla)
      PrintColor.find(@red.id).merge_into!(@black)
      assert_equal [ @pla, @black ], [ print.reload.print_material, print.print_color ]
      assert_equal [ [ "PLA", "Not said", 1, 5 ] ], report
    end
  end

  test "a problem with some of a print doesn't take its grams along" do
    with_print_queue(@world) do
      print = taken(quantity: 2)
      start(print, material: @petg, grams: "8")
      printed(print)
      @actions.drop_off(print, by: @world.printer_a, place: print_shelf)
      rejected = @actions.problem(print, by: @world.requester, comment: "Cracked", quantity: 1)
      assert_equal [ nil, nil, @petg ], [ rejected.grams, rejected.planned_grams, rejected.print_material ]
    end
  end

  test "the migration goes both ways" do
    migration = AddFilamentToPrintJobs.new
    names = %w[planned_grams print_color_id print_material_id]
    there = -> { PrintJob.connection.columns(:print_jobs).map(&:name).intersection(names).sort }
    migration.suppress_messages { migration.migrate(:down) }
    assert_empty there.call
    migration.suppress_messages { migration.migrate(:up) }
    assert_equal names, there.call
  ensure
    PrintJob.reset_column_information
  end

  private

  def taken(quantity: 1, **part)
    print_at(@world, :taken, print_request: open_print_request(@world, parts: [ { name: "Bracket", quantity: quantity, **part } ]))
  end

  def started
    taken.tap { |print| start(print, material: @petg, grams: "20") }
  end

  def start(print, **details)
    @actions.start(print, by: @world.printer_a, **details)
  end

  def printed(print, **details)
    @actions.printed(print, by: @world.printer_a, **details)
  end

  def events(print, action)
    print.print_part.print_request.events.reload.select { |event| event.action == action }
  end

  def report
    PrintQueue::FilamentReport.new.rows.map { |row| [ row.material, row.filament_owner, row.prints, row.grams.to_f ] }
  end
end
