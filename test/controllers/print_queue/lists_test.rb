require "test_helper"
require "support/print_queue_world"

# The tables on 3D print requests and To print: Do first and Keep files in a
# row, coming back to the list as it was, sorting, and a row's details.
class PrintQueue::ListsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include ActionView::RecordIdentifier
  include PrintQueueWorld

  ROWS = "tbody tr:not([data-row-details])".freeze
  FLAGS = %i[do_first keep_files].freeze

  setup do
    host! "localhost"
    @world = build_print_queue_world
  end

  test "whoever may change Do first and Keep files gets a button; everyone else sees Yes or nothing" do
    managers = %i[admin club_manager print_manager]
    with_print_queue(@world) do
      off = open_print_request(@world)
      on = open_print_request(@world)
      on.update_columns(do_first: true, keep_files: true)

      (@world.to_h.select { |_, value| value.is_a?(Person) }.keys - [ :guardian ]).each do |name|
        may = { do_first: name.in?(managers), keep_files: name.in?([ *managers, :requester ]) }
        lists = { print_queue_requests_path(show: "all") => "requests" }
        lists[print_queue_prints_path] = "to_print" if name.in?(managers + %i[printer_a printer_b resin_printer])
        lists.each do |path, back|
          as name
          get path
          FLAGS.each { |flag| assert_flag(off, flag, on: false, button: may[flag], back: back, message: "#{name} #{back}") }
          FLAGS.each { |flag| assert_flag(on, flag, on: true, button: may[flag], back: back, message: "#{name} #{back}") }
        end

        FLAGS.each do |flag|
          as name
          post flag_path(off, flag), params: { on: "1", back: "requests" }
          assert_equal may[flag], off.reload.public_send(flag), "#{name} #{flag}"
          off.update_columns(flag => false)
        end
      end

      as :guardian
      get print_queue_requests_path
      assert_response :redirect
      FLAGS.each do |flag|
        as :guardian
        post flag_path(off, flag), params: { on: "1", back: "requests" }
        assert_response :not_found
      end
    end
  end

  test "Do first isn't offered on a finished request or a draft, nor Keep files on a draft or cleared files" do
    with_print_queue(@world) do
      done = print_at(@world, :collected).print_part.print_request
      cleared = print_at(@world, :collected).print_part.print_request
      cleared.update_columns(files_cleared_at: Time.current)
      draft = draft_print_request(@world, by: @world.print_manager)
      as :print_manager
      get print_queue_requests_path(show: "all")
      assert_flag(done, :do_first, on: false, button: false)
      assert_flag(done, :keep_files, on: false, button: true)
      assert_flag(cleared, :keep_files, on: false, button: false)
      FLAGS.each { |flag| assert_flag(draft, flag, on: false, button: false) }
      get print_queue_request_path(cleared)
      assert_select "button", text: "Keep these files", count: 0
    end
  end

  test "the button says what it's for and what it changes to" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      as :print_manager
      get print_queue_prints_path
      assert_select "button[aria-label=?]", "Do first, #{print_request.number_text}: no. Change to yes", "No"
      post flag_path(print_request, :do_first), params: { on: "1", back: "to_print" }
      follow_redirect!
      assert_select "button[aria-label=?]", "Do first, #{print_request.number_text}: yes. Change to no", "Yes"
    end
  end

  test "a change comes back to the list with its search, page and sort" do
    with_print_queue(@world) do
      spare_requests(Kaminari.config.default_per_page + 2)
      as :print_manager
      shown = { search: "spare", show: "all", page: "2", q: { s: "number asc" } }
      get print_queue_requests_path(shown)
      rows = css_select(ROWS).map { |row| row["id"] }
      assert_equal 2, rows.size
      form = css_select("##{rows.first} form[action*=do_first]").first
      assert_equal "results", form["data-turbo-frame"]
      sent = form.css("input[type=hidden]").to_h { |input| [ input["name"], input["value"] ] }
      post form["action"], params: Rack::Utils.parse_nested_query(sent.to_query), headers: { "Turbo-Frame" => "results" }

      assert_redirected_to print_queue_requests_path(shown)
      assert_response :see_other
      assert_nil flash[:notice]
      follow_redirect!(headers: { "Turbo-Frame" => "results" })
      assert_equal rows, css_select(ROWS).map { |row| row["id"] }
      assert_select "##{rows.first} button", "Yes"
    end
  end

  test "To print comes back with its filters" do
    with_print_queue(@world) do
      petg = PrintMaterial.find_by!(name: "PETG")
      print_request = open_print_request(@world, parts: [ { name: "A", print_material_id: petg.id } ])
      as :print_manager
      get print_queue_prints_path(material_id: petg.id)
      assert_select "form[action*=do_first] input[name='list[material_id]'][value=?]", petg.id
      post flag_path(print_request, :do_first), params: { on: "1", back: "to_print", list: { material_id: petg.id, show: "all" } }
      assert_redirected_to print_queue_prints_path(material_id: petg.id)
      assert_equal "This request is at the top of the queue", flash[:notice]
    end
  end

  test "a return to anywhere else goes to the request" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      as :print_manager
      [ nil, "", "nonsense", "https://elsewhere.example", "//elsewhere.example", "print_queue_settings_path", { "requests" => "1" }, [ "requests" ] ].each do |back|
        post flag_path(print_request, :keep_files), params: { on: "1", back: back, list: "x" }
        assert_redirected_to print_queue_request_path(print_request), back.inspect
      end
      # What's sent with it can't change where it goes either.
      post flag_path(print_request, :keep_files), params: { on: "1", back: "requests", list: { host: "elsewhere.example", only_path: "false", search: "a" } }
      assert_redirected_to print_queue_requests_path(search: "a")
      post flag_path(print_request, :keep_files), params: { on: "1", back: "requests", list: "x" }
      assert_redirected_to print_queue_requests_path
    end
  end

  test "a request that finished meanwhile says so in the list" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      PrintQueue::Actions.cancel(print_request, by: @world.requester)
      as :print_manager
      frame = { "Turbo-Frame" => "results" }
      post flag_path(print_request, :do_first), params: { on: "1", back: "requests", list: { show: "all" } }, headers: frame
      assert_redirected_to print_queue_requests_path(show: "all")
      follow_redirect!(headers: frame)
      assert_select "#results .alert", "You are not allowed to do that"
      assert_not print_request.reload.do_first?
    end
  end

  test "each column sorts over every page, and requests that tie come once each" do
    with_print_queue(@world) do
      spare_requests(Kaminari.config.default_per_page)
      last = open_print_request(@world, title: "zz last", by: @world.teammate, needed_by: PrintQueue.today, asap: true,
        parts: [ { name: "A" }, { name: "B" }, { name: "C" } ])
      last.update_columns(do_first: true, keep_files: true)
      first = open_print_request(@world, title: nil, needed_by: PrintQueue.today + 90, parts: [ { name: "Aa first" }, { name: "B" } ])

      as :follower
      { "number asc" => last, "display_title desc" => last, "display_title asc" => first, "part_count desc" => last, "needed_by asc" => last,
        "asap desc" => last, "do_first desc" => last, "keep_files desc" => last, "requested_by_name desc" => last }.each do |sort, top|
        pages = [ 1, 2 ].map do |page|
          get print_queue_requests_path(show: "all", page: page, q: { s: sort })
          assert_response :success
          css_select(ROWS).map { |row| row["id"] }
        end
        assert_equal PrintRequest.count, pages.flatten.uniq.size, sort
        assert_equal dom_id(top), pages.flatten.first, sort unless sort == "number asc"
        assert_equal dom_id(first), pages.flatten.last, sort if sort == "number asc"
      end
      # No date is last whichever way.
      %w[asc desc].each do |way|
        get print_queue_requests_path(show: "all", q: { s: "needed_by #{way}" })
        assert_operator css_select(ROWS).map { |row| row["id"] }.index(dom_id(first)), :<, 2, way
      end
      assert_equal %w[Number Name Requester Parts Due\ by ASAP Do\ first Keep\ files], css_select("thead a").map { |link| link.text[/[A-Za-z ]+/].strip }
    end
  end

  test "neither list asks more queries for more requests, whoever looks" do
    with_print_queue(@world) do
      Printer.create!(name: "Workshop printer", bed_x: 250, bed_y: 210, bed_z: 210)
      materials = PrintMaterial.all.to_a
      add = lambda do |index|
        print_request = open_print_request(@world, title: nil, by: index.odd? ? @world.requester : @world.teammate, parts: [
          { name: "A", quantity: 3, print_material_id: materials[index].id, print_color_id: PrintColor.first.id, print_strength_id: PrintStrength.first.id }, { name: "B", file: "cube.3mf" } ])
        part = print_request.print_parts.first
        [ @world.printer_a, @world.printer_b ].each { |person| PrintQueue::Actions.take(print_request, by: person, expected_on: Date.tomorrow, parts: { part.id => 1 }) }
        PrintFile.where(print_part: print_request.print_parts).update_all(size_x: 1, size_y: 2, size_z: 3)
      end
      add.call(0)
      add.call(1)
      paths = { print_queue_requests_path(show: "all") => %i[teammate requester printer_a print_manager], print_queue_prints_path => %i[resin_printer print_manager] }
      counts = -> { paths.map { |path, names| names.map { |name| as(name); get(path); queries_for { get(path) } } } }
      # Those who have some of these prints see more of their own on To print.
      few = counts.call
      (2..4).each { |index| add.call(index) }
      assert_equal few, counts.call
    end
  end

  test "the details say what each part needs, what's left and who has it" do
    with_print_queue(@world) do
      petg = PrintMaterial.find_by!(name: "PETG")
      print_request = open_print_request(@world, purpose: "Holds the arm", parts: [
        { name: "Corner", quantity: 5, print_material_id: petg.id, must_fit: "The bore", note: "<b>Careful</b>" },
        { name: "Plate", quantity: 1, file: nil, url: "https://models.example/plate" } ])
      corner = print_request.print_parts.first
      corner.current_file.update_columns(size_x: 142, size_y: 88, size_z: 30.5)
      Printer.create!(name: "Workshop printer", bed_x: 250, bed_y: 210, bed_z: 210)
      PrintQueue::Actions.take(print_request, by: @world.printer_a, expected_on: Date.tomorrow, parts: { corner.id => 2 })

      as :printer_b
      [ print_queue_requests_path(show: "all"), print_queue_prints_path ].each do |path|
        get path
        row = css_select("##{dom_id(print_request)}").first
        details = css_select("##{dom_id(print_request, :details)}[data-row-details].d-none").first
        assert_equal details["id"], row.at_css("button[data-action='row-details#toggle'][aria-expanded=false]")["aria-controls"]
        assert_equal row.css("> td").size, details.at_css("> td")["colspan"].to_i
        assert_equal css_select("table.print-queue-list thead th").size, row.css("> td").size
        text = details.text.squish
        [ "Holds the arm", "5 × Corner 3 to print · 2 taken Printera Example has 2, expected #{I18n.l(Date.tomorrow, format: :short)}", "Material: PETG",
          "142 × 88 × 30.5 mm", "Fits: Workshop printer", "Must fit exactly: The bore", "<b>Careful</b>", "Download version 1", "View in 3D",
          "1 × Plate 1 to print", "Open link", "Files are deleted 12 months after it's finished." ].each { |words| assert_includes text, words }
        assert_equal 1, details.css("[data-controller=print-queue-preview]").size
      end
      assert_select "##{dom_id(print_request)} td:nth-child(5)", "4"
    end
  end

  test "the files line follows the setting, the request and what was kept" do
    with_print_queue(@world, prints_keep_files_months: "1") do
      open = open_print_request(@world, title: "Open")
      done = print_at(@world, :collected).print_part.print_request
      kept = open_print_request(@world, title: "Kept")
      kept.update_columns(keep_files: true)
      cleared = print_at(@world, :collected).print_part.print_request
      cleared.update_columns(files_cleared_at: Time.current)
      draft = draft_print_request(@world)
      as :requester
      get print_queue_requests_path(show: "all")
      long = ->(date) { I18n.l(date, format: :long) }
      { open => "Files are deleted 1 month after it's finished.", done => "Files are deleted on #{long.(PrintQueue.today + 1.month)}.",
        kept => "Files are kept.", cleared => "Files were deleted on #{long.(Date.current)}." }.each do |print_request, words|
        assert_select "##{dom_id(print_request, :details)}", /#{Regexp.escape(words)}/
      end
      assert_select "##{dom_id(draft, :details)}", { text: /Files are/, count: 0 }
    end
    with_print_queue(@world, prints_keep_files_months: "") do
      as :requester
      get print_queue_requests_path(show: "all")
      assert_equal 1, response.body.scan(/Files (are|were not) /).size # only the one kept
    end
  end

  test "Take asks for a date from today on, and how many only when there's a choice" do
    with_print_queue(@world) do
      one = open_print_request(@world)
      several = open_print_request(@world, parts: [ { name: "Gear", quantity: 4 } ])
      parts = open_print_request(@world, parts: [ { name: "Gear" }, { name: "Shaft" } ])
      as :printer_a
      pages = [ one, several, parts ].index_with { |print_request| [ print_queue_prints_path, print_queue_request_path(print_request) ] }
      { one => [], several => [ "of 4 × Gear" ], parts => [ "of 1 × Gear", "of 1 × Shaft" ] }.each do |print_request, labels|
        pages[print_request].each do |path|
          get path
          form = css_select("form[action='#{print_queue_prints_path}']").find { |found| found.at_css("[name=print_request_id]")["value"] == print_request.id }
          assert_equal labels, form.css("label").map { |label| label.text.squish }.grep(/\Aof /)
          assert_equal labels.size, form.css("input[type=number]").size
          date = form.at_css("input[type=date][name=expected_on]")
          assert_equal [ nil, PrintQueue.today.iso8601, true ], [ date["value"], date["min"], date.key?("required") ]
          assert_empty form.css("input[type=radio], details")
          assert_equal %w[Cancel Take], form.css("button").map(&:text)
        end
      end

      post print_queue_prints_path, params: { print_request_id: one.id, expected_on: "" }
      assert_equal "Say when it will be ready.", flash[:alert]
      post print_queue_prints_path, params: { print_request_id: one.id, expected_on: "pick", picked_on: PrintQueue.today.iso8601 }
      assert_equal "Say when it will be ready.", flash[:alert]
      post print_queue_prints_path, params: { print_request_id: one.id, expected_on: (PrintQueue.today - 1).iso8601 }
      assert_equal "Choose today or a later day.", flash[:alert]
      assert_empty one.print_jobs.reload
      post print_queue_prints_path, params: { print_request_id: one.id, expected_on: PrintQueue.today.iso8601 }
      assert_equal [ PrintQueue.today ], one.print_jobs.reload.map(&:expected_on)
    end
  end

  test "each step's button says what its form's does" do
    with_print_queue(@world) do
      print_at(@world, :taken)
      print_at(@world, :printing)
      print_at(@world, :printed)
      as :printer_a
      get print_queue_prints_path
      steps = css_select("#my_prints details.print-queue-step")
      labels = steps.reject { |step| step.at_css("> summary").text == "More" }.map do |step|
        submit = step.css("form button[type=submit]").sole
        assert_equal step.at_css("> summary").text, submit.text
        assert_equal "Cancel", submit.previous_element.text
        submit.text
      end
      assert_equal [ "Already printed", "Change the date", "Dropped off", "Give back", "Printed", "Start" ], labels.uniq.sort
      assert_select "#my_prints", { text: /them again/, count: 0 }
    end
  end

  private

  def as(name)
    sign_out :user
    sign_in @world[name].user
  end

  def flag_path(print_request, flag)
    public_send(:"#{flag}_print_queue_request_path", print_request)
  end

  def spare_requests(count)
    count.times do |index|
      PrintRequest.create!(requested_by: @world.requester, purpose: "Spare", status: :open, submitted_at: Time.current, title: "Spare #{index}")
    end
  end

  def assert_flag(print_request, flag, on:, button:, back: "requests", message: nil)
    heading = flag == :do_first ? "Do first" : "Keep files"
    index = css_select("thead th").index { |cell| cell.text.strip.start_with?(heading) }
    cell = css_select("##{dom_id(print_request)} > td")[index]
    assert_equal on ? "Yes" : "No", cell["data-filter-value"], message
    assert_empty cell.css("input:not([type=hidden]), select, textarea")
    if button
      assert_equal [ on ? "Yes" : "No", "btn btn-sm #{on ? "btn-primary" : "btn-outline-secondary"}" ], cell.css("button").sole.then { |found| [ found.text, found["class"] ] }, message
      assert_equal [ on ? "0" : "1", back ], cell.css("[name=on], [name=back]").sort_by { |input| -input["name"].size }.map { |input| input["value"] }.reverse, message
    else
      assert_equal [ on ? "Yes" : "", 0 ], [ cell.text.strip, cell.css("form").size ], message
    end
  end
end
