require "test_helper"
require "support/print_queue_world"

# A part's size and the printers it fits, on each page that shows them.
class PrintQueue::SizesTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include PrintQueueWorld

  setup do
    host! "localhost"
    @world = build_print_queue_world
    Printer.create!(name: "Workshop printer", bed_x: 250, bed_y: 210, bed_z: 210)
    Printer.create!(name: "Small printer", bed_x: 100, bed_y: 100, bed_z: 100)
    Printer.create!(name: "Resting printer", bed_x: 500, bed_y: 500, bed_z: 500, taking_prints: false)
    Printer.create!(name: "Unmeasured printer")
    Printer.create!(name: "Printera's printer", owner: @world.printer_a, bed_x: 220, bed_y: 220, bed_z: 250)
  end

  test "the request page names the group's printers and the viewer's own" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      sized(print_request, 142, 88, 30.5)

      { requester: "Fits: Workshop printer", printer_b: "Fits: Workshop printer", print_manager: "Fits: Workshop printer",
        printer_a: "Fits: Printera's printer, Workshop printer" }.each do |name, fits|
        view print_queue_request_path(print_request), as: name
        assert_select "[data-controller=print-queue-size]", text: /142 × 88 × 30\.5 mm\s+#{Regexp.escape(fits)}\s*\z/
      end
    end
  end

  test "a part too big for all of them says so, and one with no bed sizes to go by says nothing" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      sized(print_request, 300, 10, 10)
      view print_queue_request_path(print_request), as: :requester
      assert_select "[data-controller=print-queue-size]", text: /Too big for Small printer or Workshop printer/

      Printer.update_all(bed_x: nil)
      view print_queue_request_path(print_request), as: :requester
      assert_select "[data-controller=print-queue-size]", text: "300 × 10 × 10 mm"
    end
  end

  test "a size that's on its way, then one that wasn't read" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "A" }, { name: "B", file: "block.step" }, { name: "C", file: nil, url: "https://models.example/c" } ])
      first, step, link = print_request.print_parts.to_a
      view size_path(first), as: :requester
      assert_select "[data-reading]", text: "Reading the size…"
      view size_path(step), as: :requester
      assert_select "[data-controller=print-queue-size]", text: "Size not read"
      assert_select "[data-reading]", count: 0
      view size_path(link), as: :requester
      assert_empty response.body.strip

      travel PrintFile::READING_TIME + 1.second do
        view size_path(first), as: :requester
        assert_select "[data-reading]", count: 0
        assert_select "[data-controller=print-queue-size]", text: "Size not read"
      end
    end
  end

  test "a part's size is only for those who may see its request" do
    with_print_queue(@world) do
      part = open_print_request(@world).print_parts.first
      %i[requester teammate printer_a admin].each do |name|
        view size_path(part), as: name
        assert_response :success, name
      end
      view size_path(part), as: :guardian
      assert_response :not_found

      draft = draft_print_request(@world).print_parts.first
      view size_path(draft), as: :printer_a
      assert_response :not_found
    end
  end

  test "the inches question is for the requester, and follows the units on the form" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      part = sized(print_request, 1, 2, 3)
      view print_queue_request_path(print_request), as: :printer_a
      assert_no_match(/Is this file in inches/, response.body)
      view print_queue_request_path(print_request), as: :requester
      assert_match "Is this file in inches?", response.body

      get size_path(part), params: { form: 1, units: "" }
      assert_match "Yes, inches", response.body
      get size_path(part), params: { form: 1, units: "inches" }
      assert_no_match(/Is this file in inches/, response.body)
      assert_match "25.4 × 50.8 × 76.2 mm", response.body
      get size_path(part), params: { form: 1, units: "cubits" }
      assert_match "1 × 2 × 3 mm", response.body
      assert_nil part.reload.units
    end
  end

  test "To print shows sizes, and Fits my printers" do
    with_print_queue(@world) do
      { "Fits" => [ 200, 200, 200 ], "Too big" => [ 251, 1, 1 ], "Unread" => nil }.each do |title, size|
        print_request = open_print_request(@world, title: title)
        sized(print_request, *size) if size
      end
      view print_queue_prints_path, as: :printer_a
      assert_equal [ "Fits", "Too big", "Unread" ], waiting_titles
      assert_match "200 × 200 × 200 mm", response.body
      assert_match "Fits: Printera&#39;s printer, Workshop printer", response.body

      get print_queue_prints_path(fits: 1)
      assert_equal [ "Fits" ], waiting_titles
      assert_select "input[name=fits][checked]"

      view print_queue_prints_path(fits: 1), as: :printer_b
      assert_equal [ "Fits", "Too big", "Unread" ], waiting_titles
      assert_select "input[name=fits]", count: 0, message: "no printer of their own"
      assert_no_match(/Printera&#39;s printer/, response.body)
    end
  end

  test "Fits my printers and Material are asked of the same part" do
    with_print_queue(@world) do
      petg, pla = PrintMaterial.find_by!(name: "PETG"), PrintMaterial.find_by!(name: "PLA")
      print_request = open_print_request(@world, title: "Pair", parts: [ { name: "Big", print_material_id: petg.id }, { name: "Little", print_material_id: pla.id } ])
      print_request.print_parts.zip([ 900, 9 ]) { |part, side| part.current_file.update_columns(size_x: side, size_y: 9, size_z: 9) }

      view print_queue_prints_path(fits: 1, material_id: pla.id), as: :printer_a
      assert_equal [ "Pair" ], waiting_titles
      get print_queue_prints_path(fits: 1, material_id: petg.id)
      assert_empty waiting_titles
      assert_match "Nothing that&#39;s waiting fits your printers.", response.body
    end
  end

  test "more requests to print don't take more queries" do
    with_print_queue(@world) do
      add = -> { sized(open_print_request(@world), 10, 10, 10) }
      add.call
      view print_queue_prints_path, as: :printer_a
      one = queries_for { get print_queue_prints_path }
      3.times { add.call }
      assert_operator queries_for { get print_queue_prints_path }, :<=, one
    end
  end

  test "View in 3D is on a stored STL or 3MF, and its library waits to be asked for" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "A" }, { name: "B", file: "cube.3mf" }, { name: "C", file: "block.step" } ])
      view print_queue_request_path(print_request), as: :printer_a
      assert_select "button", text: "View in 3D", count: 2
      assert_select "[data-print-queue-preview-type-value='3mf']", count: 1
      assert_match %r{"three": "/assets/three-}, response.body
      assert_select "link[rel=modulepreload][href*='/three-'], link[rel=modulepreload][href*=model_viewer]", count: 0
      assert_select "link[rel=modulepreload][href*=print_queue_preview_controller]", count: 1

      print_request.print_parts.first.current_file.file.purge
      get print_queue_request_path(print_request)
      assert_select "button", text: "View in 3D", count: 1
    end
  end

  private

  def view(path, as:)
    sign_in @world[as].user
    get path
  end

  def size_path(part)
    size_print_queue_request_part_path(part.print_request, part)
  end

  def sized(print_request, *size)
    part = print_request.print_parts.first
    part.current_file.update_columns(size_x: size[0], size_y: size[1], size_z: size[2])
    part
  end

  def waiting_titles
    css_select("#waiting_requests a.fw-semibold").map { |link| link.text.sub(/\A#\d+ /, "") }.sort
  end
end
