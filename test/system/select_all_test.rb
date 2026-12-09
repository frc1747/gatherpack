require "application_system_test_case"

# Tick-all boxes (select_all_controller.js) on lists added to an existing
# page: one without groups, as Housekeeping marks it up, and one with two
# groups of items.
class SelectAllTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers

  ITEMS = %w[a-1 a-2 a-3 b-1 b-2].freeze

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

  test "without groups the all box ticks and clears every item" do
    add_list <<~HTML
      <input type="checkbox" id="all" aria-label="Select all" data-select-all-target="all" data-action="select-all#toggle">
      <input type="checkbox" id="item-1" data-select-all-target="item">
      <input type="checkbox" id="item-2" data-select-all-target="item">
      <input type="checkbox" id="item-3" data-select-all-target="item">
    HTML

    check "all"
    assert_ticks [ true, true, true ], %w[item-1 item-2 item-3]
    uncheck "all"
    assert_ticks [ false, false, false ], %w[item-1 item-2 item-3]
  end

  test "the all box ticks and clears every item and every group box" do
    add_grouped_list

    check "all"
    assert_ticks [ true ] * 5, ITEMS
    assert_box "group-a", :ticked
    assert_box "group-b", :ticked

    uncheck "all"
    assert_ticks [ false ] * 5, ITEMS
    assert_box "group-a", :clear
    assert_box "group-b", :clear
  end

  test "a group box ticks and clears only its own items" do
    add_grouped_list

    check "group-a"
    assert_ticks [ true, true, true, false, false ], ITEMS
    assert_box "group-b", :clear
    assert_box "all", :indeterminate

    check "group-b"
    assert_box "all", :ticked

    uncheck "group-a"
    assert_ticks [ false, false, false, true, true ], ITEMS
    assert_box "all", :indeterminate
  end

  test "clearing one item leaves its group box and the all box part-ticked; ticking every item ticks them" do
    add_grouped_list
    check "all"

    uncheck "a-2"
    assert_box "group-a", :indeterminate
    assert_box "group-b", :ticked
    assert_box "all", :indeterminate

    check "a-2"
    assert_box "group-a", :ticked
    assert_box "all", :ticked

    ITEMS.each { |id| uncheck id }
    assert_box "group-a", :clear
    assert_box "group-b", :clear
    assert_box "all", :clear

    ITEMS.each { |id| check id }
    assert_box "group-a", :ticked
    assert_box "group-b", :ticked
    assert_box "all", :ticked
  end

  test "a group box clicked while part-ticked ticks its whole group" do
    add_grouped_list
    check "b-1"
    assert_box "group-b", :indeterminate

    find_field("group-b").click
    assert_ticks [ true, true ], %w[b-1 b-2]
    assert_box "group-b", :ticked
  end

  test "with a table filter on, the boxes leave the hidden items alone, and they stay unticked once shown" do
    add_filtered_table

    check "all"
    assert_ticks [ true, true, true, false, false ], ITEMS
    assert_box "group-a", :ticked
    assert_box "group-b", :clear
    assert_box "all", :ticked

    check "group-b"
    assert_ticks [ false, false ], %w[b-1 b-2]

    within("#kit-select") { click_on "Clear filters" }
    assert_field "b-1", disabled: false
    assert_ticks [ true, true, true, false, false ], ITEMS
    assert_box "group-b", :clear
    assert_box "all", :indeterminate
  end

  test "with a table filter on, ticking every item shown ticks the all box" do
    add_filtered_table

    %w[a-1 a-2 a-3].each { |id| check id }
    assert_box "group-a", :ticked
    assert_box "all", :ticked
  end

  private

  # A Columns table filtered by its Request column to "A": rows a-1..a-3
  # (request A) show, b-1 and b-2 (request B) are hidden and their boxes
  # disabled. The group boxes sit above the table.
  def add_filtered_table
    helpers = ApplicationController.helpers
    rows = ITEMS.map do |id|
      box = %(<input type="checkbox" id="#{id}" data-select-all-target="item" data-select-all-group="#{id[0]}" data-action="select-all#sync">)
      "<tr><td>#{box}</td><td>#{id[0].upcase}</td><td>Item #{id}</td></tr>"
    end
    html = helpers.tag.div(id: "kit-select", data: helpers.column_chooser_data("kit-select", controller: "select-all")) do
      <<~HTML.html_safe
        <input type="checkbox" id="group-a" aria-label="Tick all from A" data-select-all-target="group" data-select-all-group="a" data-action="select-all#toggleGroup">
        <input type="checkbox" id="group-b" aria-label="Tick all from B" data-select-all-target="group" data-select-all-group="b" data-action="select-all#toggleGroup">
        <div class="table-responsive"><table class="table">
          <thead><tr>
            <th><input type="checkbox" id="all" aria-label="Tick all" data-select-all-target="all" data-action="select-all#toggle"></th>
            <th>Request</th><th>Item</th>
          </tr></thead>
          <tbody>#{rows.join}</tbody>
        </table></div>
      HTML
    end
    visit badge_types_path(tf: { "Request" => "A" })
    execute_script("localStorage.clear()")
    assert_selector "main"
    execute_script(<<~JS, html)
      document.querySelector("main").insertAdjacentHTML("afterbegin", arguments[0])
    JS
    wait_for_select_all
    assert_field "b-1", disabled: true, visible: :hidden
  end

  # Groups "a" (3 items) and "b" (2 items), each item calling sync.
  def add_grouped_list
    items = ITEMS.map do |id|
      %(<input type="checkbox" id="#{id}" data-select-all-target="item" data-select-all-group="#{id[0]}" data-action="select-all#sync">)
    end
    add_list <<~HTML
      <input type="checkbox" id="all" aria-label="Tick all" data-select-all-target="all" data-action="select-all#toggle">
      <input type="checkbox" id="group-a" aria-label="Tick all from A" data-select-all-target="group" data-select-all-group="a" data-action="select-all#toggleGroup">
      #{items[0..2].join("\n")}
      <input type="checkbox" id="group-b" aria-label="Tick all from B" data-select-all-target="group" data-select-all-group="b" data-action="select-all#toggleGroup">
      #{items[3..4].join("\n")}
    HTML
  end

  def add_list(boxes)
    visit badge_types_path
    assert_selector "main"
    execute_script(<<~JS, boxes)
      document.querySelector("main").insertAdjacentHTML("afterbegin", `<div id="kit-select" data-controller="select-all">${arguments[0]}</div>`)
    JS
    wait_for_select_all
  end

  # Stimulus loads controllers after the page, so wait until select-all has
  # connected to #kit-select before clicking.
  def wait_for_select_all
    within_retries("select-all never connected") do
      evaluate_script(<<~JS)
        !!window.Stimulus?.getControllerForElementAndIdentifier(document.getElementById("kit-select"), "select-all")
      JS
    end
  end

  def assert_ticks(expected, ids)
    script = "arguments[0].map((id) => document.getElementById(id).checked)"
    within_retries("#{ids} should be ticked #{expected}") { evaluate_script(script, ids) == expected }
  end

  def assert_box(id, state)
    expected = { ticked: [ true, false ], indeterminate: [ false, true ], clear: [ false, false ] }.fetch(state)
    script = "[document.getElementById(arguments[0]).checked, document.getElementById(arguments[0]).indeterminate]"
    within_retries("#{id} should be #{state}") { evaluate_script(script, id) == expected }
  end

  # Retries the block until it's true, for up to Capybara's wait time.
  def within_retries(message)
    page.document.synchronize do
      raise Capybara::ExpectationNotMet, message unless yield
    end
    assert true
  end
end
