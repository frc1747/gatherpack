require "application_system_test_case"
require "csv"
require_relative "../support/forms_world"
require_relative "../support/settings_test_helper"

# On a form's results page the labels and totals follow the table's heading
# filters and sort, and Download CSV carries them.
class FormResultsFiltersSystemTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers
  include FormsWorld

  setup do
    # config.hosts allows localhost, not Capybara's default 127.0.0.1.
    @always_include_port = Capybara.always_include_port
    Capybara.app_host = "http://localhost"
    Capybara.always_include_port = true
    @restore_settings = SettingsTestHelper.apply(feature_forms: "true")

    build_person_fields_world
    @form = create_world_form("Lunch", respond: "self_and_leaders")
    @sandwich = add_choice(@form, "Sandwich", [ "Slim 1", "Slim 4", "Big John" ])
    respond(@form, :a1, as: :a1, answers: { @sandwich.key => "Slim 4" })
    respond(@form, :a2, as: :a2, answers: { @sandwich.key => "Slim 4" })
    respond(@form, :b1, as: :b1, answers: { @sandwich.key => "Big John" })
    sign_in person(:pack_leader).user
  end

  teardown do
    @restore_settings&.call
    Capybara.app_host = nil
    Capybara.always_include_port = @always_include_port
  end

  test "labels and totals keep to the rows the heading filters leave, in the table's order" do
    visit form_path(@form)
    assert_equal({ "Slim 1" => "0", "Slim 4" => "2", "Big John" => "1" }, totals.slice("Slim 1", "Slim 4", "Big John"))
    assert_equal labels.size, labels(shown: true).size, "with no filter every label is there"

    within "#responses" do
      find("button[aria-label='Filter Sandwich']").click
      find("input[data-table-filter-tick='Sandwich'][value='Slim 4']").check
    end
    assert_selector "#responses tbody tr", count: 2, visible: true
    assert_equal({ "Slim 1" => "0", "Slim 4" => "2", "Big John" => "0" }, totals.slice("Slim 1", "Slim 4", "Big John"))
    assert_equal [ person(:a1), person(:a2) ].map(&:identifier_name), labels(shown: true)

    person_heading = find("#responses th", text: "Person", match: :first)
    2.times { person_heading.find("[data-table-filter-label]").click }
    assert_selector "#responses th[aria-sort=descending]"
    assert_equal [ person(:a2), person(:a1) ].map(&:identifier_name), labels(shown: true)

    find("a[data-table-filter-clear]", text: "Clear filters").click
    assert_equal "1", totals["Big John"]
    assert_includes labels(shown: true), person(:b1).identifier_name
  end

  test "Download CSV carries the heading filters and sort" do
    visit form_path(@form)
    within "#responses" do
      find("button[aria-label='Filter Sandwich']").click
      find("input[data-table-filter-tick='Sandwich'][value='Slim 4']").check
    end
    # Keep the click from downloading; the carry has already set the URL by then.
    link = find("a", text: "Download CSV")
    execute_script("arguments[0].addEventListener('click', (event) => event.preventDefault(), { once: true })", link)
    link.click
    query = Rack::Utils.parse_nested_query(URI(link[:href]).query)
    assert_equal({ @sandwich.id => "Slim 4" }, query["tf"])
  end

  test "two questions with the same label filter apart, on screen and in the CSV" do
    second = add_choice(@form, "Sandwich", [ "Slim 4", "Big John" ])
    respond(@form, :a1, as: :a1, answers: { @sandwich.key => "Slim 4", second.key => "Big John" })
    respond(@form, :b1, as: :b1, answers: { @sandwich.key => "Big John", second.key => "Slim 4" })
    b1 = person(:b1).identifier_name

    visit form_path(@form)
    find("#responses th[data-column-key='#{second.id}'] button[aria-label='Filter Sandwich']").click
    find("#responses th[data-column-key='#{second.id}'] input[value='Slim 4']").check

    assert_selector "#responses tbody tr", count: 1, visible: true
    assert_equal [ b1 ], all("#responses tbody tr", visible: true).map { |row| row.find("td", match: :first).text }
    assert_equal [ b1 ], labels(shown: true)
    first_totals, second_totals = all("#totals .col-12").map { |block| block.all("tr").to_h { |row| row.all("td").map(&:text) } }
    assert_equal({ "Slim 4" => "0", "Big John" => "1" }, first_totals.slice("Slim 4", "Big John"), "B1's answer to the first one")
    assert_equal({ "Slim 4" => "1", "Big John" => "0" }, second_totals.slice("Slim 4", "Big John"))

    link = find("a", text: "Download CSV")
    execute_script("arguments[0].addEventListener('click', (event) => event.preventDefault(), { once: true })", link)
    link.click
    assert_equal({ second.id => "Slim 4" }, Rack::Utils.parse_nested_query(URI(link[:href]).query)["tf"])
    csv = evaluate_async_script("fetch(arguments[0]).then((response) => response.text()).then(arguments[1])", link[:href])
    assert_equal [ "B1" ], CSV.parse(csv).drop(1).map { |row| row[1] }, "the CSV holds the people on screen"
  end

  test "A form page Print carries both sorts: it prints the table and labels in the on-screen order" do
    visit form_path(@form)
    person_heading = find("#responses th", text: "Person", match: :first)
    2.times { person_heading.find("[data-table-filter-label]").click }
    assert_selector "#responses th[aria-sort=descending]", text: "Person"
    find("#responses th[data-column-key='#{@sandwich.id}'] [data-table-filter-label]").click
    assert_selector "[data-table-filter-sorted]", text: "Sorted by Sandwich, then Person"
    on_screen = shown_rows
    answered = %i[ b1 a2 a1 ].map { |name| "person_#{person(name).id}" }
    assert_equal answered, on_screen & answered, "Big John before Slim 4, then by name, Z to A (not the loaded order)"

    execute_script(<<~JS)
      window.print = () => {
        window.printedRows = [ ...document.querySelectorAll("#responses tbody tr[id]") ].filter((row) => !row.hidden).map((row) => row.id)
        window.printedLabels = [ ...document.querySelectorAll("#labels [data-form-results-target=label]") ].filter((label) => !label.hidden).map((label) => label.dataset.person)
      }
    JS
    click_button "Print"
    assert_equal on_screen, evaluate_script("window.printedRows")
    assert_equal on_screen, evaluate_script("window.printedLabels"), "labels print in the table's order"
    assert_equal answered, evaluate_script("window.printedRows") & answered
    assert_equal answered, evaluate_script("window.printedLabels") & answered
  end

  test "Who to include opens its pickers in the bar, and the state line says who is counted" do
    visit form_path(@form)
    assert_no_selector "select#question_form_id"
    choose "Only people who answered another form"
    find("select#question_form_id").select "Lunch"
    find("select#question_id_#{@form.id}").select "Sandwich"
    within("[data-form-population-target=answers]:not([hidden])") { check "Slim 4" }
    click_button "Show", match: :first

    assert_selector ".screen-state-line", text: "Only people who answered \"Sandwich\" on Lunch: Slim 4. · Change"
    assert_equal({ "Slim 4" => "2", "Big John" => "0" }, totals.slice("Slim 4", "Big John"))
    choose "Everyone the form asks"
    assert_no_selector "select#question_form_id"
    assert_selector "select#question_form_id[disabled]", visible: :hidden
    assert_selector "input[name='answers[#{@sandwich.id}][]'][disabled]", visible: :hidden, count: 3
    click_button "Show", match: :first
    assert_no_selector ".screen-state-line", text: "Only people who answered"
    query = Rack::Utils.parse_nested_query(URI(current_url).query)
    assert_equal "asked", query["who"]
    assert_nil query["question_id"], "the pickers' fields aren't sent"
    assert_nil query["answers"]
  end

  private

  def shown_rows
    evaluate_script('[ ...document.querySelectorAll("#responses tbody tr[id]") ].filter((row) => !row.hidden).map((row) => row.id)')
  end

  def totals
    all("#totals tr").to_h { |row| row.all("td").map(&:text) }
  end

  # Labels print only; read them whether or not they're on screen.
  def labels(shown: false)
    evaluate_script(<<~JS, shown)
      [ ...document.querySelectorAll("#labels [data-form-results-target=label]") ]
        .filter((label) => !arguments[0] || !label.hidden)
        .map((label) => label.querySelector(".fw-bold").textContent.trim())
    JS
  end
end
