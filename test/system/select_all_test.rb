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
    assert_equal [ true, true, true ], ticks(%w[item-1 item-2 item-3])
    uncheck "all"
    assert_equal [ false, false, false ], ticks(%w[item-1 item-2 item-3])
  end

  test "the all box ticks and clears every item and every group box" do
    add_grouped_list

    check "all"
    assert_equal [ true ] * 5, ticks(ITEMS)
    assert_box "group-a", :ticked
    assert_box "group-b", :ticked

    uncheck "all"
    assert_equal [ false ] * 5, ticks(ITEMS)
    assert_box "group-a", :clear
    assert_box "group-b", :clear
  end

  test "a group box ticks and clears only its own items" do
    add_grouped_list

    check "group-a"
    assert_equal [ true, true, true, false, false ], ticks(ITEMS)
    assert_box "group-b", :clear
    assert_box "all", :indeterminate

    check "group-b"
    assert_box "all", :ticked

    uncheck "group-a"
    assert_equal [ false, false, false, true, true ], ticks(ITEMS)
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
    assert_equal [ true, true ], ticks(%w[b-1 b-2])
    assert_box "group-b", :ticked
  end

  private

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
    assert_selector "#kit-select #all"
  end

  def ticks(ids)
    ids.map { |id| find_field(id).checked? }
  end

  def assert_box(id, state)
    expected = { ticked: [ true, false ], indeterminate: [ false, true ], clear: [ false, false ] }.fetch(state)
    actual = evaluate_script("[document.getElementById(arguments[0]).checked, document.getElementById(arguments[0]).indeterminate]", id)
    assert_equal expected, actual, "#{id} should be #{state}"
  end
end
