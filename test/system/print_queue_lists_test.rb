require "application_system_test_case"
require "support/print_queue_world"

# The tables of requests on 3D print requests and To print, and the forms
# that take a button's place, at phone and desktop width.
class PrintQueueListsTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers
  include ActionView::RecordIdentifier
  include PrintQueueWorld

  WIDTHS = { "phone" => [ 390, 844 ], "desktop" => [ 1400, 1000 ] }.freeze

  setup do
    @saved_host = [ Capybara.app_host, Capybara.always_include_port ]
    Capybara.app_host = "http://localhost"
    Capybara.always_include_port = true
    @world = build_print_queue_world
  end

  teardown do
    page.driver.browser.manage.window.resize_to(1400, 1400)
    Capybara.app_host, Capybara.always_include_port = @saved_host
  end

  WIDTHS.each do |name, size|
    test "curates the queue from To print, #{name}" do
      with_print_queue(@world) do
        soon, later, last = queue
        Printer.create!(name: "Workshop printer", bed_x: 250, bed_y: 210, bed_z: 210)
        visit_as @world.print_manager, print_queue_prints_path, size
        assert_equal [ soon, later, last ].map(&:display_title), titles
        assert_no_overflow
        screenshot "to-print-#{name}"

        # Its place in the page, what's open and the button's focus all stay.
        open_details later
        assert_text "3 to print · 2 taken"
        entries = evaluate_script("history.length")
        press "Do first, #{last.number_text}: no. Change to yes"
        assert_selector named("Do first, #{last.number_text}: yes. Change to no")
        assert_equal [ last, soon, later ].map(&:display_title), titles
        assert_selector "##{dom_id(later, :details)}", visible: true
        assert_equal dom_id(last, :do_first), evaluate_script("document.activeElement.id")
        assert_operator evaluate_script("document.querySelector('.print-queue-list').parentElement.scrollLeft"), :>, 0 if name == "phone"

        press "Keep files, #{later.number_text}: no. Change to yes"
        assert_selector named("Keep files, #{later.number_text}: yes. Change to no")
        assert_text "Files are kept."
        assert_equal entries, evaluate_script("history.length")
        assert_equal [ true, true ], [ last.reload.do_first, later.reload.keep_files ]
        assert_no_overflow
        assert_details_fit later
        screenshot "to-print-open-#{name}"

        # A sort moves the details with their row, and a change keeps it.
        sort_by "Name"
        assert_equal %w[Bracket Gearbox Motor\ plate], titles
        assert_equal dom_id(later), evaluate_script("document.getElementById('#{dom_id(later, :details)}').previousElementSibling.id")
        press "Do first, #{soon.number_text}: no. Change to yes"
        assert_selector named("Do first, #{soon.number_text}: yes. Change to no")
        assert_equal %w[Bracket Gearbox Motor\ plate], titles
      end
    end

    test "takes from a row, #{name}" do
      with_print_queue(@world) do
        _, later, = queue
        Printer.create!(name: "Workshop printer")
        visit_as @world.printer_b, print_queue_prints_path, size
        press "Take #{later.number_text}"
        assert_equal "take_#{later.id}_#{later.print_parts.first.id}", evaluate_script("document.activeElement.id")
        assert_one_take_for later
        assert_field "of 3 × Gear", with: "3"
        assert_field "of 1 × Shaft", with: "1"
        assert_no_overflow
        assert_details_fit later
        screenshot "take-#{name}"

        click_button "Cancel"
        assert_no_field "of 3 × Gear"
        assert_text "Holds the arm"
        assert_equal "Take #{later.number_text}", evaluate_script("document.activeElement.getAttribute('aria-label')")
        assert_one_take_for later

        # Closing the details closes the form in them.
        press "Take #{later.number_text}"
        press "Details of #{later.number_text} #{later.display_title}"
        assert_no_text "Holds the arm"
        assert_one_take_for later

        press "Take #{later.number_text}"
        fill_in "of 3 × Gear", with: "2"
        fill_in "of 1 × Shaft", with: "0"
        # Nothing goes without a date.
        within("##{dom_id(later, :take)}") { click_button "Take", exact: true }
        assert_equal "take_#{later.id}_expected_on", evaluate_script("document.activeElement.id")
        fill_in_date "When will it be ready?", PrintQueue.today
        within("##{dom_id(later, :take)}") { click_button "Take", exact: true }
        assert_text "You took 2 × Gear."
        assert_equal [ PrintQueue.today, 2 ], later.print_jobs.find_by(person: @world.printer_b).then { |print| [ print.expected_on, print.quantity ] }
      end
    end

    test "changes Keep files on the request list and stays there, #{name}" do
      with_print_queue(@world) do
        queue.first.update_columns(status: :changes_requested)
        visit_as @world.print_manager, print_queue_requests_path(show: "all", q: { s: "display_title asc" }), size
        first = PrintRequest.find_by!(title: "Bracket")
        path = evaluate_script("location.href")
        assert_no_selector "[data-table-filter-menu]", visible: :all
        press "Keep files, #{first.number_text}: no. Change to yes"
        assert_selector named("Keep files, #{first.number_text}: yes. Change to no")
        assert_equal path, evaluate_script("location.href")
        assert_equal %w[Bracket Gearbox Motor\ plate], titles
        assert_no_overflow
        screenshot "requests-#{name}"
      end
    end

    test "Take on the request page goes while its form is open, #{name}" do
      with_print_queue(@world) do
        single = open_print_request(@world, title: "Bracket")
        Printer.create!(name: "Workshop printer")
        visit_as @world.print_manager, print_queue_request_path(single), size
        assert_button "Do first"
        assert_button "Keep these files"
        assert_no_selector ".screen-action-row", text: "Keep these files", visible: :all
        assert_no_overflow
        screenshot "request-page-#{name}"

        settle
        find("summary", text: "Take", exact_text: true).click
        assert_no_selector "summary", text: "Take", exact_text: true
        assert_button "Take", exact: true, count: 1
        assert_no_text "How many?"
        assert_equal "take_#{single.id}_expected_on", evaluate_script("document.activeElement.id")
        fill_in_date "When will it be ready?", Date.tomorrow
        click_button "Cancel"
        assert_no_button "Take", exact: true
        assert_equal "SUMMARY Take", evaluate_script("`${document.activeElement.tagName} ${document.activeElement.textContent}`")
        page.send_keys :enter
        assert_field "When will it be ready?", with: ""
        fill_in_date "When will it be ready?", Date.tomorrow
        click_button "Take", exact: true
        assert_text "You took 1 × Bracket."

        click_button "Keep these files"
        assert_button "Stop keeping these files"
        click_button "Do first"
        assert_button "Stop doing first"
        assert single.reload.then { |now| now.keep_files? && now.do_first? }
      end
    end
  end

  test "the details button works by keyboard" do
    with_print_queue(@world) do
      soon, = queue
      visit_as @world.teammate, print_queue_requests_path(show: "all"), WIDTHS["desktop"]
      button = find("button[aria-label^='Details of #{soon.number_text} ']")
      assert_equal "false", button["aria-expanded"]
      button.send_keys :enter
      assert_equal "true", button["aria-expanded"]
      assert_selector "##{dom_id(soon, :details)}", text: "Holds the camera"
      button.send_keys :space
      assert_equal "false", button["aria-expanded"]
      assert_no_selector "##{dom_id(soon, :details)}"
    end
  end

  test "a filter hides a row with its open details, and Yes and No filter the flags" do
    with_print_queue(@world) do
      soon, later, last = queue
      PrintQueue::Actions.set_do_first(last, by: @world.print_manager)
      visit_as @world.print_manager, print_queue_prints_path(tf: { "Do first" => "Yes" }), WIDTHS["desktop"]
      assert_equal [ last.display_title ], titles
      click_on "Clear filters"
      open_details soon
      sort_by "Do first"
      assert_equal [ last, soon, later ].map(&:display_title), titles
      assert_no_selector "th[aria-sort]", text: "Material"
      assert_no_selector "[data-table-filter-menu=Material]"
      # View in 3D and the rest work in a row's details.
      within("##{dom_id(soon, :details)}") { assert_button "View in 3D" }
    end
  end

  test "each step's form takes its button's place, and Cancel brings it back" do
    with_print_queue(@world) do
      { taken: [ "Start", "Already printed", "Change the date", "Give back" ], printing: [ "Printed" ], printed: [ "Dropped off" ] }.each do |status, labels|
        print = print_at(@world, status, title: status.to_s)
        visit_as @world.printer_a, print_queue_request_path(print.print_part.print_request), WIDTHS["phone"]
        within "##{dom_id(print)}" do
          if status == :taken
            press_step "More"
            assert_no_selector "summary", text: "More"
          end
          labels.each do |label|
            press_step label
            assert_no_selector "summary", text: label, exact_text: true
            assert_button label, exact: true
            assert_includes %w[INPUT SELECT], evaluate_script("document.activeElement.tagName")
            click_button "Cancel"
            assert_selector "summary", text: label, exact_text: true
            assert_equal label, evaluate_script("document.activeElement.textContent")
          end
          if status == :taken
            click_button "Close"
            assert_selector "summary", text: "More"
          end
        end
      end
      ready = print_at(@world, :ready)
      visit_as @world.requester, print_queue_request_path(ready.print_part.print_request), WIDTHS["phone"]
      press_step "Report a problem"
      assert_no_field "How many?"
      assert_text "Either way it goes back in the queue."
      fill_in "What's wrong?", with: "Cracked"
      click_button "Report a problem"
      assert_text "It's back in the queue."
    end
  end

  WIDTHS.each do |name, size|
    test "Start twice in a row is enough, and Printed has the grams to correct, #{name}" do
      with_print_queue(@world) do
        print = print_at(@world, :taken, print_request: open_print_request(@world, parts: [ { name: "Clip", print_material_id: PrintMaterial.find_by!(name: "PETG").id } ]))
        visit_as @world.printer_a, print_queue_prints_path, size
        press_step "Start"
        assert_select "Filament", selected: "PETG"
        screenshot "start-#{name}"
        assert_no_overflow
        fill_in "Grams", with: "12.5"
        click_button "Start", exact: true
        assert_text "Started 1 × Clip."
        press_step "Printed"
        assert_field "Grams", with: "12.5"
        screenshot "printed-#{name}"
        fill_in "Grams", with: "8"
        click_button "Printed", exact: true
        assert_text "Marked 1 × Clip as printed."
        assert_equal 8, print.reload.grams
      end
    end
  end

  test "Cancel empties the form, and what follows from it" do
    with_print_queue(@world) do
      print = print_at(@world, :printing, quantity: 3)
      visit_as @world.printer_a, print_queue_request_path(print.print_part.print_request), WIDTHS["phone"]
      press_step "Printed"
      fill_in "How many came out?", with: "1"
      assert_text "If fewer, the rest:"
      click_button "Cancel"
      press_step "Printed"
      assert_field "How many came out?", with: "3"
      assert_no_text "If fewer, the rest:"
    end
  end

  private

  # Three waiting requests, in queue order.
  def queue
    petg = PrintMaterial.find_by!(name: "PETG")
    soon = open_print_request(@world, title: "Motor plate", needed_by: PrintQueue.today + 2, asap: true)
    later = open_print_request(@world, title: "Gearbox", needed_by: PrintQueue.today + 5, purpose: "Holds the arm", parts: [
      { name: "Gear", quantity: 5, print_material_id: petg.id, must_fit: "The 8 mm shaft" }, { name: "Shaft" } ])
    last = open_print_request(@world, title: "Bracket", by: @world.teammate)
    PrintFile.where(print_part: [ soon, later, last ].flat_map(&:print_parts)).update_all(size_x: 142, size_y: 88, size_z: 30.5)
    PrintQueue::Actions.take(later, by: @world.printer_a, expected_on: Date.tomorrow, parts: { later.print_parts.first.id => 2 })
    [ soon, later.reload, last ]
  end

  def visit_as(person, path, size)
    page.driver.browser.manage.window.resize_to(*size)
    sign_in person.user
    visit path
  end

  def titles
    settle
    all(".print-queue-name a", minimum: 1).map(&:text)
  end

  def press(label)
    settle
    find(named(label)).click
  end

  def named(label)
    "button[aria-label='#{label}']"
  end

  def press_step(label)
    settle
    find("summary", text: label, exact_text: true).click
  end

  def open_details(print_request)
    press "Details of #{print_request.number_text} #{print_request.display_title}"
  end

  def sort_by(name)
    settle
    find(".print-queue-list th [role=button]", text: name, exact_text: true).click
  end

  def assert_one_take_for(print_request)
    within(".print-queue-list") do
      row = evaluate_script("[ ...document.querySelectorAll('##{dom_id(print_request)} button, ##{dom_id(print_request, :details)} button') ].filter((button) => button.offsetParent && button.textContent === 'Take').length")
      assert_equal 1, row
    end
  end

  def assert_no_overflow
    assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, evaluate_script("window.innerWidth")
  end

  # Whatever the table is scrolled to, the details are all on the screen.
  def assert_details_fit(print_request)
    [ 0, 9999 ].each do |left|
      box = evaluate_script(<<~JS)
        (() => {
          const scroller = document.querySelector(".print-queue-list").parentElement
          scroller.scrollLeft = #{left}
          const box = document.querySelector("##{dom_id(print_request, :details)} .print-queue-details").getBoundingClientRect()
          const around = scroller.getBoundingClientRect()
          return [ box.left >= around.left - 1, box.right <= around.right + 1, box.right <= window.innerWidth ]
        })()
      JS
      assert_equal [ true, true, true ], box
    end
    execute_script("document.querySelector('.print-queue-list').parentElement.scrollLeft = 0")
  end

  # Typing in a date box depends on the browser's language, so set it whole.
  def fill_in_date(label, date)
    execute_script("arguments[0].value = arguments[1]", find_field(label), date.iso8601)
  end

  # Waits for fonts, layout and scrolling, so a click lands where it was aimed.
  def settle
    evaluate_async_script(<<~JS)
      const done = arguments[0]
      const steady = (before) => requestAnimationFrame(() => requestAnimationFrame(() => {
        const now = `${document.body.scrollHeight} ${window.scrollY}`
        now === before ? done(true) : steady(now)
      }))
      document.fonts.ready.then(() => steady(-1))
    JS
  end

  # SCREENSHOTS=dir keeps a picture of the page.
  def screenshot(name)
    return if ENV["SCREENSHOTS"].blank?

    window = page.driver.browser.manage.window
    size = window.size
    window.resize_to(size.width, 1500)
    execute_script("window.scrollTo({ top: 0, behavior: 'instant' })")
    settle
    page.save_screenshot(File.join(ENV["SCREENSHOTS"], "602-#{name}.png"))
    window.resize_to(size.width, size.height)
  end
end
