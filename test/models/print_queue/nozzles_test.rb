require "test_helper"
require "support/print_queue_world"

# Printers' nozzles, their types and which one is the default.
class PrintQueue::NozzlesTest < ActiveSupport::TestCase
  include PrintQueueWorld

  setup do
    PrintQueue::Lists.seed!
    @stainless, @hardened = PrintNozzleType.where(name: %w[Stainless Hardened]).order(:position).to_a
  end

  def printer(name = "Big printer", *sizes, **attributes)
    Printer.create!(name: name, **attributes).tap { |one| sizes.each { |size| one.printer_nozzles.create!(size: size) } }
  end

  def sizes_of(printer)
    printer.printer_nozzles.reload.map { |nozzle| [ nozzle.size.to_f, nozzle.default ] }
  end

  test "the first added is the default, and the first left when it goes" do
    big = printer("Big printer", 0.4, 0.6, 0.2)
    assert_equal [ [ 0.4, true ], [ 0.6, false ], [ 0.2, false ] ], sizes_of(big)

    big.printer_nozzles.last.make_default!
    assert_equal [ [ 0.4, false ], [ 0.6, false ], [ 0.2, true ] ], sizes_of(big)
    big.printer_nozzles.last.destroy!
    assert_equal [ [ 0.4, true ], [ 0.6, false ] ], sizes_of(big)
    big.printer_nozzles.last.destroy!
    big.printer_nozzles.first.destroy!
    assert_empty sizes_of(big)
    assert_raises(ActiveRecord::RecordNotUnique) do
      PrinterNozzle.transaction(requires_new: true) { PrinterNozzle.insert_all!([ 0.4, 0.6 ].map { |size| { printer_id: big.id, size: size, default: true } }) }
    end
  end

  test "a size is above 0 and below 100, and isn't there twice in one type" do
    big = printer("Big printer", 0.4)
    [ 0, -1, 100, 99.999, 0.001, nil, "wide" ].each { |size| assert_not big.printer_nozzles.new(size: size).valid?, size.inspect }
    assert_not big.printer_nozzles.new(size: 0.4).valid?
    assert big.printer_nozzles.create!(size: 0.4, print_nozzle_type: @hardened)
    assert_not big.printer_nozzles.new(size: 0.4, print_nozzle_type: @hardened).valid?
    assert_not big.printer_nozzles.new(size: 0.4, print_nozzle_type_id: SecureRandom.uuid).valid?
    assert printer("Other", 0.4).persisted?
  end

  test "merging types leaves a printer one of each size, and its default" do
    big = printer
    [ [ 0.4, @stainless ], [ 0.4, @hardened ], [ 0.6, @hardened ] ].each { |size, type| big.printer_nozzles.create!(size: size, print_nozzle_type: type) }
    big.printer_nozzles.second.make_default!
    small = printer("Small")
    small.printer_nozzles.create!(size: 0.2, print_nozzle_type: @hardened)
    assert_not @hardened.removable?

    @hardened.merge_into!(@stainless)
    assert_equal [ [ 0.4, true ], [ 0.6, false ] ], sizes_of(big)
    assert_equal [ [ 0.2, true ] ], sizes_of(small)
    assert_equal [ @stainless ], PrinterNozzle.all.map(&:print_nozzle_type).uniq
  end

  test "the migration moves each printer's nozzle to its default, and back" do
    require Rails.root.join("db/migrate/20261229200100_create_printer_nozzles").to_s
    with_one, with_none = printer("One", 0.6, 0.25), printer("None")
    with_one.printer_nozzles.second.make_default!
    migration = CreatePrinterNozzles.new
    old = -> { Printer.connection.select_rows("SELECT name, nozzle FROM printers ORDER BY name").to_h.transform_values { |size| size&.to_f } }

    migration.suppress_messages { migration.down }
    assert_equal({ "None" => nil, "One" => 0.25 }, old.call)
    migration.suppress_messages { migration.up }
    [ PrinterNozzle, PrintNozzleType ].each(&:reset_column_information)
    assert_equal [ [ with_one.id, 0.25, true, nil ] ], PrinterNozzle.pluck(:printer_id, :size, :default, :print_nozzle_type_id)
    assert_empty with_none.printer_nozzles.reload
    assert_equal %w[Stainless Hardened Brass], PrintNozzleType.ordered.pluck(:name)
  end
end
