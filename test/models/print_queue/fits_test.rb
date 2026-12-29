require "test_helper"
require "support/print_queue_world"

# Which printers a part fits, and an STL's size in inches.
class PrintQueue::FitsTest < ActiveSupport::TestCase
  include PrintQueueWorld

  test "a part fits turned any upright way" do
    printer = Printer.new(name: "Printer", bed_x: 250, bed_y: 210, bed_z: 100)

    [ 240, 200, 90 ].permutation.each { |size| assert_equal true, printer.fits?(size), size.inspect }
    assert_equal true, printer.fits?([ 250, 210, 100 ])
    assert_equal false, printer.fits?([ 250.1, 10, 10 ])
    assert_equal false, printer.fits?([ 10, 220, 220 ])
    assert_equal false, printer.fits?([ 101, 101, 101 ])
  end

  test "without the bed's or the part's size it isn't known" do
    assert_nil Printer.new(name: "Printer").fits?([ 1, 1, 1 ])
    assert_nil Printer.new(name: "Printer", bed_x: 250, bed_y: 210).fits?([ 1, 1, 1 ])
    assert_nil Printer.new(name: "Printer", bed_x: 250, bed_y: 210, bed_z: 210).fits?(nil)
  end

  test "an STL marked Inches is converted when it's shown, not where it's kept" do
    world = build_print_queue_world
    with_print_queue(world) do
      stl, three_mf = draft_print_request(world, parts: [ { name: "A" }, { name: "B", file: "cube.3mf" } ]).print_parts.map(&:current_file)
      [ stl, three_mf ].each { |file| file.update_columns(size_x: 1, size_y: 2, size_z: 3.5) }
      assert stl.maybe_inches?
      assert_not three_mf.maybe_inches?, "a 3MF says its units"

      [ stl, three_mf ].each { |file| file.print_part.units = "inches" }
      assert_equal [ 25.4, 50.8, 88.9 ], stl.outer_size
      assert_equal [ 1, 2, 3.5 ], three_mf.outer_size
      assert_not stl.maybe_inches?, "already said"
      assert_equal 1, stl.reload.size_x

      stl.size_z = 5
      assert_not stl.maybe_inches?
    end
  end
end
