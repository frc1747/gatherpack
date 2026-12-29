require "test_helper"
require "support/print_queue_world"

class PrintQueue::SetupTest < ActiveSupport::TestCase
  include PrintQueueWorld

  test "off until it's turned on" do
    feature = GatherPack::Features.all.find { |entry| entry.key == :print_queue }
    assert_not feature.default_enabled
    assert_equal [ "3D print requests", "To print", "Printers" ], feature.nav_items.map(&:label)
  end

  test "the lists start with sensible rows, and only when empty" do
    PrintQueue::Lists.models.each(&:delete_all)
    2.times { PrintQueue::Lists.seed! }

    assert_equal [ "Just for looks", "Normal", "Strong" ], PrintStrength.ordered.pluck(:name)
    assert_equal [ [ "Print shelf", false ], [ "Handed to them", true ] ], PrintPickupPlace.ordered.pluck(:name, :handed_over)
    assert_equal 6, PrintMaterial.count
    assert_equal 5, PrintColor.count
  end

  test "the request number's sequence is in schema.rb, so a loaded schema has it" do
    assert_match(/create_table "print_requests".*?t\.serial "number", null: false/m, Rails.root.join("db/schema.rb").read)
    # This database was made with db:schema:load.
    assert_predicate PrintRequest.columns_hash["number"], :serial?
  end

  test "a part's own settings win over its strength's" do
    PrintQueue::Lists.seed!
    part = PrintPart.new(print_strength: PrintStrength.find_by!(name: "Strong"), walls: 8)
    assert_equal({ layer_height: 0.2.to_d, walls: 8, infill_percent: 40 }, part.settings)
  end

  test "a material in use can be merged, even where a printer has both" do
    PrintQueue::Lists.seed!
    pla, petg = PrintMaterial.where(name: %w[PLA PETG]).order(:name).reverse
    printer = Printer.create!(name: "Shop", print_materials: [ pla, petg ])
    assert_not petg.removable?

    petg.merge_into!(pla)
    assert_equal [ pla ], printer.reload.print_materials.to_a
  end

  test "covers every column that points at a person, where people can be merged" do
    skip "GatherPack::PersonMerge is not loaded" unless defined?(GatherPack::PersonMerge)

    %w[print_requests.requested_by_id print_request_followers.person_id print_files.uploaded_by_id print_jobs.person_id
       printers.owner_id print_request_events.actor_id].each do |name|
      assert GatherPack::PersonMerge.covers?(*name.split(".")), "#{name} is not covered"
    end
  end
end
