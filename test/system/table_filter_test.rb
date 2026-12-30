require "application_system_test_case"

# Sorting a Columns table by one column, then another
# (table_filter_controller.js), on a table added to an existing page.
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

  private

  # ROWS under HEADINGS (or the given ones) in a wrapper with the Columns chooser (and so the
  # table filter), added to the top of the badge types page; before: HTML
  # in the wrapper ahead of the table.
  def add_sort_table(before: "", headings: HEADINGS, rows: ROWS)
    helpers = ApplicationController.helpers
    head = helpers.tag.thead(helpers.tag.tr(helpers.safe_join(headings.map { |heading| helpers.tag.th(heading) })))
    body = helpers.tag.tbody(helpers.safe_join(rows.map { |row| helpers.tag.tr(helpers.safe_join(row.map { |cell| helpers.tag.td(cell) })) }))
    table = helpers.tag.div(helpers.tag.table(head + body, class: "table"), class: "table-responsive")
    html = helpers.tag.div(before.html_safe + table, id: "kit-sort", data: helpers.column_chooser_data("kit-sort"))
    visit badge_types_path
    execute_script("localStorage.clear()")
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
