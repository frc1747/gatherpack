require "application_system_test_case"

# Sorting a Columns table by one column, then another
# (table_filter_controller.js), on a table added to an existing page. After a
# reload the test adds the same table again, as the page's own view would.
class TableFilterTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers

  HEADINGS = %w[Name Pizza Size Drink].freeze
  # Loaded out of order, so the page's own order is none of the sorts.
  ROWS = [
    [ "Cleo", "Veggie", "Large", "Tea" ],
    [ "ana", "Cheese", "Small", "Cola" ],
    [ "Ben", "Veggie", "Small", "Water" ],
    [ "Dev", "Cheese", "Large", "Tea" ],
    [ "Abe", "Veggie", "Large", "Cola" ],
    [ "Bea", "Veggie", "Large", "Tea" ]
  ].freeze

  setup do
    # config.hosts allows localhost, not Capybara's default 127.0.0.1.
    @always_include_port = Capybara.always_include_port
    Capybara.app_host = "http://localhost"
    Capybara.always_include_port = true

    user = User.create!(email: "admin@example.com", password: "Password1!", admin: true)
    Person.create!(user: user, first_name: "Nadia", last_name: "Northwind")
    sign_in user
  end

  teardown do
    Capybara.app_host = nil
    Capybara.always_include_port = @always_include_port
  end

  test "clicking Name, then Pizza sorts by pizza, then by name, and says so" do
    add_sort_table
    within "#kit-sort" do
      click_heading "Name"
      assert_equal %w[Abe ana Bea Ben Cleo Dev], first_cells
      assert_no_selector "[data-table-filter-sorted]", visible: true
      assert_no_selector "a", text: "Clear sort"

      click_heading "Pizza"
      assert_equal %w[ana Dev Abe Bea Ben Cleo], first_cells
      assert_selector "th[aria-sort=ascending]", text: "Pizza"
      assert_selector "th[aria-sort]", count: 1
      within "th", text: "Name" do
        assert_selector "[data-table-filter-arrow] .fa-arrow-up"
        assert_selector "[data-table-filter-arrow] sup", text: "2"
      end
      assert_selector "[data-table-filter-sorted]", text: "Sorted by Pizza, then Name"
    end
  end

  test "a row's details open below it, and sort and hide with it" do
    add_sort_table
    execute_script(<<~JS)
      const wrapper = document.querySelector("#kit-sort")
      wrapper.dataset.controller += " row-details"
      wrapper.querySelectorAll("tbody tr").forEach((row, index) => {
        const name = row.cells[0].textContent
        row.cells[0].insertAdjacentHTML("beforeend", ` <button type="button" data-action="row-details#toggle" aria-expanded="false" aria-controls="more_${index}" aria-label="Details of ${name}"><i></i></button>`)
        row.insertAdjacentHTML("afterend", `<tr id="more_${index}" class="d-none" data-row-details><td colspan="4">All about ${name} <input></td></tr>`)
      })
    JS
    within "#kit-sort" do
      assert_no_text "All about"
      find("button[aria-label='Details of Ben']").click
      find("button[aria-label='Details of Dev']").click
      assert_selector "button[aria-expanded=true]", count: 2
      click_heading "Name"
      assert_equal [ "Abe", "ana", "Bea", "Ben", "All about Ben", "Cleo", "Dev", "All about Dev" ], first_cells

      within("th", text: "Pizza") { find("[data-table-filter-menu] > button").click }
      find("[data-table-filter-tick][value=Cheese]").click
      assert_equal [ "ana", "Dev", "All about Dev" ], first_cells
      find("button[aria-label='Details of Dev']").click
      assert_equal %w[ana Dev], first_cells
      click_on "Clear filters"
      assert_equal [ "Abe", "ana", "Bea", "Ben", "All about Ben", "Cleo", "Dev" ], first_cells
    end
  end

  test "clicking the first sort again reverses only it; clicking a tie-breaker moves it to the front" do
    add_sort_table
    within "#kit-sort" do
      click_heading "Name"
      click_heading "Pizza"
      click_heading "Pizza"
      assert_equal %w[Abe Bea Ben Cleo ana Dev], first_cells
      assert_selector "th[aria-sort=descending]", text: "Pizza"

      click_heading "Name"
      assert_equal %w[Abe ana Bea Ben Cleo Dev], first_cells
      assert_selector "th[aria-sort=ascending]", text: "Name"
      within "th", text: "Pizza" do
        assert_selector "[data-table-filter-arrow] .fa-arrow-down"
        assert_selector "[data-table-filter-arrow] sup", text: "2"
      end
      assert_selector "[data-table-filter-sorted]", text: "Sorted by Name, then Pizza"

      click_heading "Name"
      assert_equal %w[Dev Cleo Ben Bea ana Abe], first_cells
    end
  end

  test "Clear sort gives back the loaded order, and four clicks keep only the last three" do
    add_sort_table
    within "#kit-sort" do
      click_heading "Name"
      click_heading "Pizza"
      click_on "Clear sort"
      assert_equal %w[Cleo ana Ben Dev Abe Bea], first_cells
      assert_no_selector "th[aria-sort]"
      assert_no_selector "[data-table-filter-arrow] svg, [data-table-filter-arrow] i, [data-table-filter-arrow] sup"
      assert_no_selector "[data-table-filter-sorted]", visible: true

      %w[Name Pizza Size Drink].each { |heading| click_heading heading }
      # Name would put Bea before Cleo; dropped, they keep the loaded order.
      assert_equal %w[Abe ana Dev Cleo Bea Ben], first_cells
      assert_selector "[data-table-filter-sorted]", text: "Sorted by Drink, then Size, then Pizza"
      within "th", text: "Size" do
        assert_selector "sup", text: "2"
      end
      within "th", text: "Pizza" do
        assert_selector "sup", text: "3"
      end
      within "th", text: "Name" do
        assert_no_selector "[data-table-filter-arrow] *"
      end
    end
  end

  test "the sorts go with a carry-marked table action, and the server gives the rows in the same order" do
    filter = ApplicationController.render(partial: "shared/filter_bar", locals: {
      url: badge_types_path, status: nil,
      table_actions: [ ScreenKit::Action.new(label: "Print", path: badge_types_path, style: :dark, data: { table_filter_carry: true }) ]
    })
    add_sort_table before: filter
    within "#kit-sort" do
      click_heading "Name"
      click_heading "Pizza"
      click_heading "Pizza"
      assert_selector ".screen-table-actions [data-table-filter-sorted]", text: "Sorted by Pizza, then Name"
      assert_equal %w[Abe Bea Ben Cleo ana Dev], first_cells
      click_on "Print"
    end

    assert_current_path(/tf_sort=/)
    query = Rack::Utils.parse_nested_query(URI.parse(current_url).query)
    assert_equal({ "tf_sort" => "Pizza,Name", "tf_dir" => "desc,asc" }, query)
    columns = HEADINGS.each_with_index.to_h { |key, index| [ key, ->(row) { row[index] } ] }
    shown = TableFilterParams.new(query["tf"], sort: query["tf_sort"], dir: query["tf_dir"]).apply(ROWS, columns)
    assert_equal %w[Abe Bea Ben Cleo ana Dev], shown.map(&:first)
  end

  test "a heading with a comma or a percent sign is carried escaped, and the server reads it back" do
    filter = ApplicationController.render(partial: "shared/filter_bar", locals: {
      url: badge_types_path, status: nil,
      table_actions: [ ScreenKit::Action.new(label: "Print", path: badge_types_path, style: :dark, data: { table_filter_carry: true }) ]
    })
    rows = [ [ "Cleo", "Yes, 50%" ], [ "ana", "No" ], [ "Ben", "Yes, 50%" ] ]
    add_sort_table before: filter, headings: [ "Name", "Paid, 50%" ], rows: rows
    within "#kit-sort" do
      click_heading "Name"
      click_heading "Paid, 50%"
      click_heading "Paid, 50%"
      assert_equal %w[Ben Cleo ana], first_cells
      click_on "Print"
    end

    assert_current_path(/tf_sort=/)
    query = Rack::Utils.parse_nested_query(URI.parse(current_url).query)
    assert_equal({ "tf_sort" => "Paid%2C 50%25,Name", "tf_dir" => "desc,asc" }, query)
    columns = { "Name" => ->(row) { row[0] }, "Paid, 50%" => ->(row) { row[1] } }
    shown = TableFilterParams.new(nil, sort: query["tf_sort"], dir: query["tf_dir"]).apply(rows, columns)
    assert_equal %w[Ben Cleo ana], shown.map(&:first)
  end

  test "a filter bar choice keeps the sort, from a bar outside the table too" do
    add_sort_table outside: shift_bar(auto_submit: true)
    within("#kit-sort") { sort_by_pizza_then_name }
    select "Evening", from: "shift"

    assert_current_path(/shift=evening/)
    assert_equal({ "shift" => "evening", "tf_sort" => "Pizza,Name", "tf_dir" => "asc,asc" }, current_query)
    add_sort_table again: true
    within "#kit-sort" do
      assert_equal %w[ana Dev Abe Bea Ben Cleo], first_cells
      assert_selector "th[aria-sort=ascending]", text: "Pizza"
      assert_selector "[data-table-filter-sorted]", text: "Sorted by Pizza, then Name"
    end
  end

  test "a More choices change keeps the sort and a ticked heading filter" do
    add_sort_table before: shift_bar(more: true)
    within "#kit-sort" do
      sort_by_pizza_then_name
      open_filter "Size"
      check "Large"
      assert_equal %w[Dev Abe Bea Cleo], first_cells
      find("summary", text: "More choices").click
      select "Evening", from: "shift"
    end

    assert_current_path(/shift=evening/)
    assert_equal({ "shift" => "evening", "tf" => { "Size" => "Large" }, "tf_sort" => "Pizza,Name", "tf_dir" => "asc,asc" }, current_query)
    add_sort_table before: shift_bar(more: true), again: true
    within "#kit-sort" do
      assert_equal %w[Dev Abe Bea Cleo], first_cells
      assert_selector "[data-table-filter-sorted]", text: "Sorted by Pizza, then Name"
      assert_selector "a", text: "Clear filters"
      open_filter "Size"
      assert_checked_field "Large"
      assert_unchecked_field "Small"
    end
  end

  test "a status pill keeps the sort" do
    add_sort_table before: shift_bar(statuses: [ { label: "All", value: nil }, { label: "Late", count: 2, value: "late" } ])
    within "#kit-sort" do
      sort_by_pizza_then_name
      click_on "Late (2)"
    end

    assert_current_path(/status=late/)
    assert_equal({ "status" => "late", "tf_sort" => "Pizza,Name", "tf_dir" => "asc,asc" }, current_query)
  end

  test "unticking a column in Columns keeps the sort, even the sorted column" do
    add_sort_table before: shift_bar(auto_submit: true)
    within "#kit-sort" do
      sort_by_pizza_then_name
      click_on "Columns"
      uncheck "Drink"
      assert_equal %w[ana Dev Abe Bea Ben Cleo], first_cells
      assert_selector "[data-table-filter-sorted]", text: "Sorted by Pizza, then Name"

      uncheck "Pizza"
      assert_equal %w[ana Dev Abe Bea Ben Cleo], first_cells
      assert_selector "[data-table-filter-sorted]", text: "Sorted by Pizza, then Name"
      assert_selector "th", text: "Pizza", visible: :hidden
    end
  end

  test "switching a print view's print type keeps the order Print carried" do
    print = ScreenKit::Action.new(label: "Print", path: badge_types_path(print: 1), style: :dark, data: { table_filter_carry: true })
    add_sort_table before: shift_bar(table_actions: [ print ])
    within "#kit-sort" do
      sort_by_pizza_then_name
      click_on "Print"
    end
    assert_current_path(/print=1/)

    # The print view: the same table under its print type choice.
    add_sort_table before: print_type_bar, again: true
    select "Labels", from: "print_type"
    assert_current_path(/print_type=labels/)
    query = current_query
    assert_equal({ "print" => "1", "print_type" => "labels", "tf_sort" => "Pizza,Name", "tf_dir" => "asc,asc" }, query)
    columns = HEADINGS.each_with_index.to_h { |key, index| [ key, ->(row) { row[index] } ] }
    shown = TableFilterParams.new(query["tf"], sort: query["tf_sort"], dir: query["tf_dir"]).apply(ROWS, columns)
    assert_equal %w[ana Dev Abe Bea Ben Cleo], shown.map(&:first)

    add_sort_table before: print_type_bar, again: true
    within("#kit-sort") { assert_equal %w[ana Dev Abe Bea Ben Cleo], first_cells }
  end

  test "a reload keeps the sort and filters; Clear sort and Clear filters take them out of the URL" do
    add_sort_table
    within "#kit-sort" do
      click_heading "Name"
      click_heading "Pizza"
      click_heading "Pizza"
      open_filter "Drink"
      check "Tea"
      check "Cola"
    end
    assert_equal({ "tf" => { "Drink" => %w[Tea Cola] }, "tf_sort" => "Pizza,Name", "tf_dir" => "desc,asc" }, current_query)

    refresh
    add_sort_table again: true
    within "#kit-sort" do
      assert_equal %w[Abe Bea Cleo ana Dev], first_cells
      assert_selector "th[aria-sort=descending]", text: "Pizza"
      assert_selector "[data-table-filter-sorted]", text: "Sorted by Pizza, then Name"
      click_on "Clear sort"
      assert_equal %w[Cleo ana Dev Abe Bea], first_cells
    end
    assert_equal({ "tf" => { "Drink" => %w[Tea Cola] } }, current_query)

    within("#kit-sort") { click_on "Clear filters" }
    assert_equal({}, current_query)
    refresh
    add_sort_table again: true
    within "#kit-sort" do
      assert_equal %w[Cleo ana Ben Dev Abe Bea], first_cells
      assert_no_selector "th[aria-sort]"
    end
  end

  test "keys the table doesn't have, values no row has and a fourth sort are left out" do
    visit badge_types_path(tf: { "Colour" => "Red", "Drink" => "Milk", "Size" => "Small" }, tf_sort: "Colour,Size,Name,Drink,Pizza", tf_dir: "asc,desc,desc,asc,asc")
    execute_script("localStorage.clear()")
    add_sort_table again: true
    within "#kit-sort" do
      # Each direction is the one in its key's place: Name descending.
      assert_equal %w[Ben ana], first_cells
      assert_selector "[data-table-filter-sorted]", text: "Sorted by Size, then Name, then Drink"
      open_filter "Drink"
      assert_no_checked_field
    end
    # The URL then holds what the table shows.
    assert_no_current_path(/Colour/)
    assert_equal({ "tf" => { "Size" => "Small" }, "tf_sort" => "Size,Name,Drink", "tf_dir" => "desc,desc,asc" }, current_query)
  end

  test "a status pill and a Print link in a bar outside the table carry the sort and filters" do
    print = ScreenKit::Action.new(label: "Print", path: badge_types_path(print: 1), style: :dark, data: { table_filter_carry: true })
    bar = shift_bar(statuses: [ { label: "All", value: nil }, { label: "Late", count: 2, value: "late" } ], table_actions: [ print ])
    add_sort_table outside: bar
    within("#kit-sort") { sort_by_pizza_then_name }
    click_on "Late (2)"
    assert_current_path(/status=late/)
    assert_equal({ "status" => "late", "tf_sort" => "Pizza,Name", "tf_dir" => "asc,asc" }, current_query)

    add_sort_table outside: bar, again: true
    within "#kit-sort" do
      open_filter "Drink"
      check "Tea"
    end
    click_on "Print"
    assert_current_path(/print=1/)
    assert_equal({ "print" => "1", "tf" => { "Drink" => "Tea" }, "tf_sort" => "Pizza,Name", "tf_dir" => "asc,asc" }, current_query)
  end

  test "a filter whose value is gone after a bar change leaves the URL, and isn't carried after" do
    print = ScreenKit::Action.new(label: "Print", path: badge_types_path(print: 1), style: :dark, data: { table_filter_carry: true })
    bar = shift_bar(auto_submit: true, table_actions: [ print ])
    add_sort_table outside: bar
    within "#kit-sort" do
      open_filter "Drink"
      check "Water"
      assert_equal %w[Ben], first_cells
    end
    select "Evening", from: "shift"
    assert_current_path(/shift=evening/)

    # Evening's rows have no Water: the filter is off on screen and in the URL.
    add_sort_table outside: shift_bar(auto_submit: true, table_actions: [ print ], selected: "evening"), rows: ROWS.reject { |row| row.last == "Water" }, again: true
    within("#kit-sort") { assert_equal %w[Cleo ana Dev Abe Bea], first_cells }
    assert_no_current_path(/Water/)
    assert_equal({ "shift" => "evening" }, current_query)

    select "Morning", from: "shift"
    assert_current_path(/shift=morning/)
    assert_equal({ "shift" => "morning" }, current_query)
    add_sort_table outside: bar, again: true
    within "#kit-sort" do
      assert_equal %w[Cleo ana Ben Dev Abe Bea], first_cells
      assert_no_selector "a", text: "Clear filters"
    end
    click_on "Print"
    assert_current_path(/print=1/)
    assert_equal({ "print" => "1" }, current_query)
  end

  test "a field named method in the filter bar doesn't stop the sort being carried" do
    add_sort_table outside: shift_bar(auto_submit: true, name: :method)
    within("#kit-sort") { sort_by_pizza_then_name }
    select "Evening", from: "method"
    assert_current_path(/method=evening/)
    assert_equal({ "method" => "evening", "tf_sort" => "Pizza,Name", "tf_dir" => "asc,asc" }, current_query)
  end

  test "with no table yet (an empty list), a carry link takes along what the URL holds" do
    visit badge_types_path(tf: { "Name" => "Ana" }, tf_sort: "Name", tf_dir: "desc")
    helpers = ApplicationController.helpers
    html = helpers.tag.div(helpers.link_to("All", badge_types_path(status: "all"), data: { table_filter_carry: true }) + helpers.tag.p("No one yet."),
      id: "kit-empty", data: helpers.column_chooser_data("kit-empty"))
    execute_script(<<~JS, html)
      document.querySelector("main").insertAdjacentHTML("afterbegin", arguments[0])
    JS
    within("#kit-empty") { click_on "All" }
    assert_current_path(/status=all/)
    assert_equal({ "status" => "all", "tf" => { "Name" => "Ana" }, "tf_sort" => "Name", "tf_dir" => "desc" }, current_query)
  end

  test "two tables with a shared Name heading each change only their own filters, and the last sort is kept" do
    add_two_tables
    within("#kit-b") { click_heading "Name" }
    within "#kit-a" do
      open_filter "Team"
      check "Build"
    end
    assert_equal({ "tf" => { "Team" => "Build" }, "tf_sort" => "Name", "tf_dir" => "asc" }, current_query)

    within "#kit-a" do
      open_filter "Name"
      check "Ana"
    end
    within("#kit-b") { click_heading "Amount" }
    assert_equal({ "tf" => { "Team" => "Build", "Name" => "Ana" }, "tf_sort" => "Amount,Name", "tf_dir" => "asc,asc" }, current_query)

    within("#kit-a") { click_on "Clear filters" }
    assert_equal({ "tf_sort" => "Amount,Name", "tf_dir" => "asc,asc" }, current_query)

    refresh
    add_two_tables again: true
    within("#kit-b") { assert_equal %w[Cleo Ana], first_cells }
    within("#kit-a") { assert_equal %w[Ana Ben], first_cells }
    assert_equal({ "tf_sort" => "Amount,Name", "tf_dir" => "asc,asc" }, current_query)
  end

  test "a carry-marked button in a form outside the table carries the sort" do
    helpers = ApplicationController.helpers
    form = helpers.tag.form(helpers.hidden_field_tag(:kind, "list", id: nil) + helpers.tag.button("Download", type: "submit", class: "btn btn-secondary", data: { table_filter_carry: true }),
      action: badge_types_path, method: "get", id: "kit-download")
    add_sort_table outside: form
    within("#kit-sort") { sort_by_pizza_then_name }
    within("#kit-download") { click_on "Download" }
    assert_current_path(/kind=list/)
    assert_equal({ "kind" => "list", "tf_sort" => "Pizza,Name", "tf_dir" => "asc,asc" }, current_query)
  end

  test "a status pill inside one table's wrapper carries every table's filters and the page's sort" do
    add_two_tables before_a: shift_bar(statuses: [ { label: "All", value: nil }, { label: "Late", count: 2, value: "late" } ])
    within("#kit-b") { click_heading "Amount" }
    within "#kit-a" do
      open_filter "Team"
      check "Build"
    end
    within "#kit-b" do
      open_filter "Name"
      check "Cleo"
    end
    within("#kit-a") { click_on "Late (2)" }
    assert_current_path(/status=late/)
    assert_equal({ "status" => "late", "tf" => { "Team" => "Build", "Name" => "Cleo" }, "tf_sort" => "Amount", "tf_dir" => "asc" }, current_query)
  end

  test "the URL is left alone while Turbo shows a cached copy of the page" do
    visit badge_types_path(tf: { "Drink" => "Milk" })
    execute_script("localStorage.clear(); document.documentElement.setAttribute('data-turbo-preview', '')")
    add_sort_table again: true
    within("#kit-sort") { assert_equal %w[Cleo ana Ben Dev Abe Bea], first_cells }
    assert_equal({ "tf" => { "Drink" => "Milk" } }, current_query)

    # The page itself: the same table, and now the URL is tidied.
    execute_script("document.documentElement.removeAttribute('data-turbo-preview'); document.getElementById('kit-sort').remove()")
    add_sort_table again: true
    assert_no_current_path(/Milk/)
    assert_equal({}, current_query)
  end

  test "a sort restored before the Columns chooser connects moves beside it once it does" do
    visit badge_types_path(tf_sort: "Pizza,Name", tf_dir: "asc,asc")
    execute_script("localStorage.clear()")
    helpers = ApplicationController.helpers
    head = helpers.tag.thead(helpers.tag.tr(helpers.safe_join(HEADINGS.map { |heading| helpers.tag.th(heading) })))
    body = helpers.tag.tbody(helpers.safe_join(ROWS.map { |row| helpers.tag.tr(helpers.safe_join(row.map { |cell| helpers.tag.td(cell) })) }))
    # The table filter alone first, as when its module loads before the chooser's.
    html = helpers.tag.div(helpers.tag.div(helpers.tag.table(head + body, class: "table"), class: "table-responsive"),
      id: "kit-sort", data: { controller: "table-filter", column_chooser_key_value: "kit-sort" })
    execute_script(<<~JS, html)
      document.querySelector("main").insertAdjacentHTML("afterbegin", arguments[0])
    JS
    assert_selector "div[data-table-filter-clear] [data-table-filter-sorted]", text: "Sorted by Pizza, then Name"

    execute_script("document.getElementById('kit-sort').dataset.controller = 'table-filter column-chooser'")
    within "#kit-sort" do
      assert_selector "[data-column-chooser-menu] [data-table-filter-sorted]", text: "Sorted by Pizza, then Name"
      assert_no_selector "div[data-table-filter-clear]"
      assert_equal %w[ana Dev Abe Bea Ben Cleo], first_cells
    end
  end

  test "a copy of the page Turbo cached sorted breaks ties and clears by the order rows were loaded in" do
    add_sort_table
    within("#kit-sort") { sort_by_pizza_then_name }
    # As Turbo restores its cached copy, under the given URL.
    restore_copy = ->(query) do
      execute_script(<<~JS, query)
        const wrapper = document.getElementById("kit-sort")
        const html = wrapper.outerHTML
        wrapper.remove()
        history.replaceState(history.state, "", location.pathname + arguments[0])
        document.querySelector("main").insertAdjacentHTML("afterbegin", html)
      JS
    end

    restore_copy.call("?tf_sort=Pizza&tf_dir=asc")
    within "#kit-sort" do
      # Ties keep the loaded order (Cleo, Ben, Abe, Bea), not the cached Name order.
      assert_equal %w[ana Dev Cleo Ben Abe Bea], first_cells
      assert_selector "th[aria-sort=ascending]", text: "Pizza"
    end

    restore_copy.call("")
    within "#kit-sort" do
      assert_equal %w[Cleo ana Ben Dev Abe Bea], first_cells
      assert_no_selector "th[aria-sort]"
    end
  end

  private

  def sort_by_pizza_then_name
    click_heading "Name"
    click_heading "Pizza"
    assert_selector "[data-table-filter-sorted]", text: "Sorted by Pizza, then Name"
  end

  # A filter bar on the badge types page with a Shift select (or one with
  # the given name), as a field (or under More choices with more: true);
  # selected: the choice the page was shown with.
  def shift_bar(more: false, name: :shift, selected: nil, **locals)
    helpers = ApplicationController.helpers
    shift = helpers.label_tag(name, "Shift") + helpers.select_tag(name, helpers.options_for_select([ [ "Morning", "morning" ], [ "Evening", "evening" ] ], selected))
    ApplicationController.render(partial: "shared/filter_bar", locals: { url: badge_types_path, status: nil, **(more ? { more: shift } : { fields: shift }), **locals })
  end

  # A print view's print type choice, applied at once.
  def print_type_bar
    helpers = ApplicationController.helpers
    type = helpers.label_tag(:print_type, "Print type") + helpers.select_tag(:print_type, helpers.options_for_select([ [ "List", "list" ], [ "Labels", "labels" ] ], current_query["print_type"]))
    ApplicationController.render(partial: "shared/filter_bar", locals: { url: badge_types_path, status: nil, params: { print: 1 }, fields: type, auto_submit: true })
  end

  def current_query
    Rack::Utils.parse_nested_query(URI.parse(current_url).query)
  end

  def open_filter(name)
    find("[aria-label='Filter #{name}']", match: :first).click
  end

  # ROWS under HEADINGS (or the given ones) in a wrapper with the Columns chooser (and so the
  # table filter), added to the top of the badge types page; before: HTML
  # in the wrapper ahead of the table; outside: HTML ahead of the wrapper.
  # again: true adds it to the page already open (after a reload), keeping
  # the Columns choice.
  def add_sort_table(before: "", outside: "", headings: HEADINGS, rows: ROWS, again: false)
    helpers = ApplicationController.helpers
    head = helpers.tag.thead(helpers.tag.tr(helpers.safe_join(headings.map { |heading| helpers.tag.th(heading) })))
    body = helpers.tag.tbody(helpers.safe_join(rows.map { |row| helpers.tag.tr(helpers.safe_join(row.map { |cell| helpers.tag.td(cell) })) }))
    table = helpers.tag.div(helpers.tag.table(head + body, class: "table"), class: "table-responsive")
    html = outside.html_safe + helpers.tag.div(before.html_safe + table, id: "kit-sort", data: helpers.column_chooser_data("kit-sort"))
    unless again
      visit badge_types_path
      execute_script("localStorage.clear()")
    end
    assert_selector "main"
    execute_script(<<~JS, html)
      document.querySelector("main").insertAdjacentHTML("afterbegin", arguments[0])
    JS
  end

  # Two Columns tables on the badge types page, both with a Name heading:
  # #kit-a with Team, #kit-b with Amount; before_a: HTML in #kit-a ahead of
  # its table.
  def add_two_tables(again: false, before_a: "")
    helpers = ApplicationController.helpers
    build = ->(id, headings, rows, before = "") do
      head = helpers.tag.thead(helpers.tag.tr(helpers.safe_join(headings.map { |heading| helpers.tag.th(heading) })))
      body = helpers.tag.tbody(helpers.safe_join(rows.map { |row| helpers.tag.tr(helpers.safe_join(row.map { |cell| helpers.tag.td(cell) })) }))
      helpers.tag.div(before.html_safe + helpers.tag.div(helpers.tag.table(head + body, class: "table"), class: "table-responsive"), id: id, data: helpers.column_chooser_data(id))
    end
    html = build.call("kit-a", %w[Name Team], [ %w[Ana Build], %w[Ben Design] ], before_a) + build.call("kit-b", %w[Name Amount], [ %w[Ana 5], %w[Cleo 3] ])
    unless again
      visit badge_types_path
      execute_script("localStorage.clear()")
    end
    assert_selector "main"
    execute_script(<<~JS, html)
      document.querySelector("main").insertAdjacentHTML("afterbegin", arguments[0])
    JS
  end

  def click_heading(name)
    find("[role=button]", text: name, exact_text: true).click
  end

  # The first cell of each row shown, in order.
  def first_cells
    all("tbody tr", visible: true).map { |row| row.find("td", match: :first).text }
  end
end
