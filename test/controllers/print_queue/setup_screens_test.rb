require "test_helper"
require "support/print_queue_world"

# What the feature adds to screens that were already there.
class PrintQueue::SetupScreensTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include PrintQueueWorld

  setup do
    host! "localhost"
    @world = build_print_queue_world
    sign_in @world.admin.user
  end

  test "Setup has a 3D Printing heading with its lists, and only while the feature is on" do
    with_print_queue(@world) do
      get setup_path
      assert_response :success
      assert_select "a[href=?]", print_queue_settings_path, text: /3D Printing/
      { print_materials: "Materials", print_colors: "Colors", print_strengths: "Strengths", print_nozzle_types: "Nozzle Types", print_pickup_places: "Pickup Places" }.each do |key, label|
        assert_select "a[href=?]", managed_list_path(key), text: /#{label}/
      end
    end
    with_print_queue(@world, feature_print_queue: "false") do
      get setup_path
      assert_select "a[href=?]", print_queue_settings_path, count: 0
    end
  end

  test "a list with nothing to explain has no description, or an empty line for one" do
    with_print_queue(@world) do
      get print_queue_settings_path
      assert_select "a[href=?] div", managed_list_path(:print_nozzle_types), 0
      assert_select "a[href=?] div", managed_list_path(:print_pickup_places), "Use the group's own places, never someone's home address."
      get managed_list_path(:print_nozzle_types)
      assert_select ".card-header .text-muted", 0
    end
  end

  test "strengths and pickup places are edited with their own fields" do
    with_print_queue(@world) do
      post managed_list_rows_path(:print_strengths), params: { row: { name: "Tough", description: "Drops", layer_height: "0.25", walls: "6", infill_percent: "60" } }
      assert_equal [ "Drops", 0.25.to_d, 6, 60 ], PrintStrength.find_by!(name: "Tough").values_at(:description, :layer_height, :walls, :infill_percent)

      get new_managed_list_row_path(:print_pickup_places)
      assert_select "input[type=checkbox][name=?]", "row[handed_over]"
    end
  end

  test "site settings link to the feature's page, or draw its settings while it's off" do
    with_print_queue(@world) do
      get settings_path
      assert_select "a[href=?]", print_queue_settings_path
    end
    with_print_queue(@world, feature_print_queue: "false") do
      get settings_path
      assert_response :success
      assert_select "option[value=?][selected]", @world.printing.id, text: @world.printing.name
      assert_select "input[type=checkbox][value=?][checked]", @world.robotics.id
    end
  end
end
