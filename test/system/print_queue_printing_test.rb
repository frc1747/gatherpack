require "application_system_test_case"
require "support/print_queue_world"

# The print team's screens on a phone: taking, printing and dropping off,
# a manager putting a print back, and setting 3D printing up.
class PrintQueuePrintingTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers
  include PrintQueueWorld

  setup do
    # The app builds URLs for localhost; browse there so redirects stay on-host.
    @always_include_port = Capybara.always_include_port
    Capybara.app_host = "http://localhost"
    Capybara.always_include_port = true
    page.driver.browser.manage.window.resize_to(390, 800)
    @world = build_print_queue_world
  end

  teardown do
    @restore&.call
    PrintQueue::Current.reset
    page.driver.browser.manage.window.resize_to(1400, 1400)
    Capybara.app_host = nil
    Capybara.always_include_port = @always_include_port
  end

  def turn_on(**overrides)
    @restore = SettingsTestHelper.apply(print_queue_settings(@world, **overrides))
    PrintQueue::Current.reset
  end

  # Opens one of the row's buttons: a disclosure, named for its print.
  def open_step(label)
    settle
    find("summary[aria-label='#{label}']").click
  end

  # Waits for the page's fonts, layout and scrolling, so a click lands on the button it
  # was aimed at and not on what moved into its place.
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

  # SCREENSHOTS=dir keeps a picture of the page at each width.
  def keep_picture(name)
    return if ENV["SCREENSHOTS"].blank?

    { "phone" => [ 390, 1500 ], "desktop" => [ 1400, 1500 ] }.each do |width, size|
      page.driver.browser.manage.window.resize_to(*size)
      settle
      page.save_screenshot(File.join(ENV["SCREENSHOTS"], "600-#{name}-#{width}.png"))
    end
    page.driver.browser.manage.window.resize_to(390, 800)
    settle
  end

  # A tick can scroll the page and change the bar under the list, moving the
  # next box.
  def tick(print)
    settle
    find("#tick_#{print.id}").click
  end

  test "take some, print them with one failing, and drop off what came out" do
    turn_on
    print_request = open_print_request(@world, title: "Gearbox", parts: [ { name: "Gear", quantity: 5 }, { name: "Shaft", quantity: 1 } ])
    sign_in @world.printer_a.user
    visit print_queue_prints_path
    assert_no_sideways_scrolling

    settle
    find("button[aria-label='Take #{print_request.number_text}']").click
    assert_operator find_button("Take", exact: true).native.size.height, :>=, 44
    fill_in "of 5 × Gear", with: "3"
    fill_in "of 1 × Shaft", with: "0"
    fill_in_date "When will it be ready?", Date.tomorrow
    click_button "Take", exact: true

    assert_text "You took 3 × Gear."
    within("#my_prints") { assert_text "Ready tomorrow" }
    within("#waiting_requests ##{ActionView::RecordIdentifier.dom_id(print_request)}") { assert_selector "td", text: "3", exact_text: true }

    open_step "Start 3 × Gear"
    click_button "Start", exact: true
    assert_text "Started 3 × Gear."
    open_step "Printed 3 × Gear"
    assert_no_text "If fewer, the rest:"
    fill_in "How many came out?", with: "2"
    choose "I'll print them again"
    click_button "Printed", exact: true

    assert_text "Marked 2 × Gear as printed."
    within("#my_prints") { assert_selector ".list-group-item", text: "1 × Gear" }
    open_step "Dropped off 2 × Gear"
    select "Print shelf", from: "Where?"
    click_button "Dropped off", exact: true

    assert_text "Dropped off 2 × Gear: Print shelf."
    within("#my_prints") { assert_no_text "2 × Gear" }
    assert_equal [ [ "ready", 2 ], [ "taken", 1 ] ], print_request.print_jobs.reload.map { |print| [ print.status, print.quantity ] }.sort
    assert_no_sideways_scrolling
  end

  test "a refused nozzle is put right and saved" do
    turn_on
    sign_in @world.printer_a.user
    visit new_print_queue_printer_path
    fill_in "Name", with: "Desk printer"
    fill_in "Size (mm)", with: "wide"
    settle
    click_on "Save"
    assert_text "Size is not a number"

    first("input[id$=_size]").fill_in with: "0.4"
    settle
    click_on "Save"
    assert_text "0.4 mm (default)"
    assert_equal [ 0.4.to_d ], PrinterNozzle.pluck(:size)
  end

  test "nozzles added in the same moment are rows of their own" do
    turn_on
    sign_in @world.printer_a.user
    visit new_print_queue_printer_path
    assert_button "Add nozzle"
    execute_script("Date.now = () => 1; document.querySelectorAll('[data-print-queue-nozzles-target=add]').forEach((button) => { button.click(); button.click() })")
    ids = all("#printer_nozzles input[id$=_size]", count: 3).map { |field| field[:id] }
    assert_equal ids.uniq, ids
  end

  test "nozzles are added and removed on the printer form" do
    turn_on
    sign_in @world.printer_a.user
    visit new_print_queue_printer_path
    fill_in "Name", with: "Desk printer"
    fill_in "Size (mm)", with: "0.4"
    select "Hardened", from: "Type"
    click_on "Add nozzle"
    within all("[data-print-queue-nozzles-target=row]", count: 2).last do
      fill_in "Size (mm)", with: "0.2"
      select "Stainless", from: "Type"
    end
    keep_picture "printer-form"
    assert_no_sideways_scrolling
    click_on "Save"
    assert_text "0.4 mm hardened (default), 0.2 mm stainless"

    settle
    click_on "Edit"
    assert_text "Edit Desk printer"
    settle
    first("label", text: "Remove").click
    assert_selector "[data-print-queue-nozzles-target=row]", count: 2 # the other, and the blank one
    assert first("input[type=radio]").checked?
    settle
    click_on "Save"
    assert_text "0.2 mm stainless (default)"
    assert_equal 1, PrinterNozzle.count
  end

  test "ticking several offers their shared step, and says which can't move" do
    turn_on
    first = print_at(@world, :taken, title: "One")
    second = print_at(@world, :taken, title: "Two")
    printing = print_at(@world, :printing, print_request: open_print_request(@world, title: "Three", parts: [ { name: "Gear" } ]))
    sign_in @world.printer_a.user
    visit print_queue_prints_path

    within("#print_batch") do
      assert_text "Tick several to move them on together."
      assert_no_button
    end
    tick first
    within("#print_batch") { select "My own", from: "Whose filament?" }
    tick printing
    assert_empty evaluate_script("[...new FormData(document.getElementById('print_batch')).keys()].filter((key) => key != 'ids[]' && key != 'authenticity_token')")
    within("#print_batch") do
      assert_text "These can't move together: "
      assert_text "1 × Gear needs Printed"
      assert_no_button
    end
    tick printing
    tick second
    within("#print_batch") do
      assert_text "2 ticked."
      click_on "Start"
    end

    assert_text "Started 1 × Bracket and 1 × Bracket."
    assert [ first, second ].all? { |print| print.reload.printing? }
    assert_equal [ "own", "own", nil ], [ first, second, printing ].map { |print| print.reload.filament_owner }
    [ first, second, printing ].each { |print| tick print }
    within("#print_batch") { click_on "Printed" }
    assert_text "as printed."
    [ first, second, printing ].each { |print| tick print }
    within("#print_batch") do
      select "Print shelf", from: "Where?"
      click_on "Dropped off"
    end
    assert_text "You haven't taken any."
    assert [ first, second, printing ].all? { |print| print.reload.ready? }
  end

  test "a manager puts someone's print back in the queue" do
    turn_on
    print = print_at(@world, :printing, title: "Camera mount")
    sign_in @world.club_manager.user
    visit print_queue_prints_path

    within("#others_prints") do
      assert_text "Printera Example has it"
      open_step "Put back in the queue: 1 × Bracket"
      fill_in "Why? (optional)", with: "Away this week"
      click_button "Put back in the queue", exact: true
    end

    assert_text "1 × Bracket went back in the queue."
    within("#waiting_requests") { assert_text "Camera mount" }
    assert print.reload.given_back?
  end

  test "setup, from nothing chosen to someone printing" do
    turn_on(prints_team: "", prints_requesters: "")
    sign_in @world.admin.user
    visit print_queue_prints_path
    assert_text "Choose who prints first."
    within("main") { click_on "3D Printing setup" }

    assert_text "Put this team directly under your main team."
    assert_text "Blank: everyone signed in, guardians too"
    select @world.printing.name, from: "Who Prints"
    check @world.robotics.name
    click_on "Save"
    assert_text "3D Printing setup was saved."
    assert_no_text "Choose who prints first."
    assert_equal [ @world.printing, [ @world.robotics ] ], [ PrintQueue::Config.print_team, PrintQueue::Config.requester_teams ]

    PrintQueue::Current.reset
    open_print_request(@world, title: "First one")
    sign_in @world.printer_a.user
    visit print_queue_prints_path
    within("#waiting_requests") { assert_text "First one" }
  end

  test "hiding a column keeps the report's totals in line, and filtering a printer list works" do
    turn_on
    page.driver.browser.manage.window.resize_to(1400, 1000)
    petg, pla = PrintMaterial.where(name: %w[PETG PLA]).order(:name).to_a
    { petg => "10.5", pla => nil }.each do |material, grams|
      print = print_at(@world, :printing, print_request: open_print_request(@world, parts: [ { name: "Clip", print_material_id: material.id } ]))
      PrintQueue::Actions.printed(print, by: @world.printer_a, grams: grams)
    end
    sign_in @world.print_manager.user
    visit print_queue_report_path
    settle

    click_on "Columns"
    within("[data-column-chooser-menu]") do
      assert_no_field "Person"
      uncheck "Material"
      uncheck "Whose filament"
    end
    assert_equal [ "Person", "Prints", "Grams", "Prints without a weight" ], shown_cells("thead")
    assert_equal [ "Total", "2", "10.5", "1" ], shown_cells("tfoot")
    assert_equal column_edges("thead"), column_edges("tfoot")

    # Totals are for every row, so they go while only some show.
    visit print_queue_report_path(tf: { "Material" => "PETG" })
    assert_selector "tbody tr", count: 1
    assert_no_selector "tfoot tr"

    Printer.create!(name: "Big printer")
    Printer.create!(name: "Desk printer", owner: @world.printer_a)
    visit print_queue_printers_path(tf: { "Whose" => "The group's" })
    assert_selector "tbody tr", count: 1, text: "Big printer"
    assert_button "Columns"
  end

  private

  # Typing in a date box depends on the browser's language, so set it whole.
  def fill_in_date(label, date)
    execute_script("arguments[0].value = arguments[1]", find_field(label), date.iso8601)
  end

  def shown_cells(section)
    all("#{section} tr:first-child > *", visible: true).map { |cell| cell.text.lines.first.to_s.strip }
  end

  # Where each shown cell of a section's first row starts.
  def column_edges(section)
    evaluate_script("[ ...document.querySelectorAll('#{section} tr:first-child > *') ].filter((cell) => cell.offsetWidth).map((cell) => Math.round(cell.getBoundingClientRect().left))")
  end

  def assert_no_sideways_scrolling
    assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, evaluate_script("document.documentElement.clientWidth")
  end
end
