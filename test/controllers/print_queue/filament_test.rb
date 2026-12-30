require "test_helper"
require "support/print_queue_world"

# The forms at Start and Printed that say what a print is printed with.
class PrintQueue::FilamentFormsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include ActionView::RecordIdentifier
  include PrintQueueWorld

  setup do
    host! "localhost"
    @world = build_print_queue_world
    @pla, @petg = %w[PLA PETG].map { |name| PrintMaterial.find_by!(name: name) }
    @black = PrintColor.find_by!(name: "Black")
    sign_in @world.printer_a.user
  end

  test "Start is filled in with what's asked for, and the person's last answer on whose" do
    with_print_queue(@world) do
      PrintQueue::Actions.start(print_at(@world, :taken), by: @world.printer_a, filament_owner: "own")
      PrintQueue::Actions.start(print_at(@world, :taken, by: @world.printer_b), by: @world.printer_b, filament_owner: "group")
      print = taken(print_material_id: @pla.id, print_color_id: @black.id)
      unsure = taken
      @pla.retire!
      get print_queue_prints_path
      form = form_for(print, :start)
      assert_equal [ "Filament", "Color", "Grams", "Whose filament?" ], form.css("label").map(&:text)
      assert_equal [ "PLA", "Black", "My own" ], form.css("option[selected]").map(&:text)
      assert_nil form.at_css("input[name=grams]")["value"]
      assert_empty form.css("[required]")
      assert_equal [ "My own" ], form_for(unsure, :start).css("option[selected]").map(&:text)
      assert_not_includes form_for(unsure, :start).css("option").map(&:text), "PLA"

      # What's sent as it stands starts it.
      post start_print_queue_print_path(print), params: { print_material_id: @pla.id, print_color_id: @black.id, grams: "", filament_owner: "own" }
      assert_equal "Started 1 × Bracket.", flash[:notice]
      post start_print_queue_print_path(unsure)
      assert unsure.reload.printing?
    end
  end

  test "Printed asks only the grams, with what was planned in the box; Already printed asks it all" do
    with_print_queue(@world) do
      print = taken(print_material_id: @pla.id)
      post start_print_queue_print_path(print), params: { print_material_id: @petg.id, grams: "12.50" }
      skipped = taken(print_material_id: @pla.id)
      get print_queue_prints_path
      form = form_for(print, :printed)
      assert_equal "12.5", form.at_css("input[name=grams]")["value"]
      assert_empty form.css("select, details")
      assert_equal [ "Filament", "Color", "Grams", "Whose filament?" ], form_for(skipped, :printed).css("label").map(&:text).last(4)
      assert_select "##{dom_id(print)}", /PETG/

      get print_queue_request_path(print.print_part.print_request)
      assert_select "#timeline li li", { text: "Printed in PETG", count: 1 }
      assert_select "#timeline", { text: /12\.5|material/i, count: 0 }

      post printed_print_queue_print_path(print), params: { good: "1", grams: "" }
      assert_nil print.reload.grams
      post printed_print_queue_print_path(skipped), params: { good: "1", grams: "4", print_material_id: @petg.id, filament_owner: "group" }
      assert_equal [ @petg.id, 4, "group" ], skipped.reload.then { |done| [ done.print_material_id, done.grams.to_i, done.filament_owner ] }
    end
  end

  test "several start at once in one filament, or each in what it asks for, and are weighed one by one" do
    with_print_queue(@world) do
      first, second = taken(print_material_id: @pla.id), taken
      get print_queue_prints_path
      assert_equal [ "What each request asks for" ] * 2, css_select("#batch_print_material_id option:first-child, #batch_print_color_id option:first-child").map { |option| option.text.presence || option["label"] }
      assert_select "#print_batch [name=grams]", 0

      post start_print_queue_prints_path, params: { ids: [ first.id, second.id ], print_material_id: "", print_color_id: @black.id, filament_owner: "group", grams: "50" }
      assert_equal [ [ @pla, @black, "group", nil ], [ nil, @black, "group", nil ] ],
        [ first, second ].map { |print| print.reload.then { |now| [ now.material_used, now.color_used, now.filament_owner, now.planned_grams ] } }

      third = taken
      post start_print_queue_prints_path, params: { ids: [ third.id, taken.id ], print_material_id: SecureRandom.uuid }
      assert_equal "Choose a filament from the list.", flash[:alert]
      assert third.reload.taken?

      # Printed together, each counts what was planned for it.
      PrintJob.where(id: [ first, second ]).update_all(planned_grams: 6)
      post printed_print_queue_prints_path, params: { ids: [ first.id, second.id ], print_material_id: @petg.id }
      assert_equal [ [ 6, nil ] ] * 2, [ first, second ].map { |print| print.reload.then { |now| [ now.grams.to_i, now.print_material ] } }
    end
  end

  private

  def taken(**part)
    print_at(@world, :taken, print_request: open_print_request(@world, parts: [ { name: "Bracket", **part } ]))
  end

  def form_for(print, step)
    css_select("form[action='#{public_send(:"#{step}_print_queue_print_path", print)}']").sole
  end
end
