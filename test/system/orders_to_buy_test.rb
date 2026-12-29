require "application_system_test_case"
require "support/orders_world"

# To buy: each store's items grouped under a heading row per request, with a
# tick box per request and one for the whole card (select_all_controller.js).
class OrdersToBuyTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers
  include OrdersWorld

  setup do
    # The app builds URLs for localhost; browse there so redirects stay on-host.
    Capybara.app_host = "http://localhost"
    Capybara.always_include_port = true
    @world = build_orders_world
    @restore = apply_orders_settings(orders_settings(@world))
    Orders::Current.reset

    depot = @world.preferred_vendor.id
    @gears = approved_request(@world, title: "Drive gears", lines: [
      { description: "Small gear", price: 30, vendor_id: depot },
      { description: "Big gear", price: 10, vendor_id: depot },
      { description: "Gear shaft", price: 20, vendor_id: depot }
    ])
    @belts = approved_request(@world, title: "Belts", by: @world.teammate, lines: [
      { description: "Long belt", price: 40, vendor_id: depot },
      { description: "Short belt", price: 5, vendor_id: depot }
    ])
    @bolts = approved_request(@world, title: "Bolts", lines: [ { description: "Bolt", price: 2, vendor_id: @world.other_vendor.id } ])
  end

  teardown do
    Capybara.app_host = nil
    @restore&.call
    Orders::Current.reset
  end

  test "each request's items sit under its own heading row" do
    visit_to_buy

    within depot_card do
      assert_equal [ [ "Drive gears", "Small gear", "Big gear", "Gear shaft" ], [ "Belts", "Long belt", "Short belt" ] ], request_blocks
      assert_text "3 items, estimated $60.00"
      assert_text "2 items, estimated $45.00"
    end
    within barn_card do
      assert_equal [ [ "Bolts", "Bolt" ] ], request_blocks
    end
  end

  test "a request's box ticks just its items and Record purchase takes exactly those" do
    visit_to_buy

    within depot_card do
      tick "Tick all from Drive gears"
      assert_ticked @gears.order_lines
      assert_ticked @belts.order_lines, false
      assert_box "Tick all from Parts Depot", :indeterminate
      click_on "Record purchase"
    end

    assert_selector "h1", text: "Record purchase"
    @gears.order_lines.each { |line| assert_field "price_#{line.id}" }
    (@belts.order_lines + @bolts.order_lines).each { |line| assert_no_field "price_#{line.id}" }
  end

  test "the card's box ticks the whole card and nothing on another" do
    visit_to_buy

    within(depot_card) { tick "Tick all from Parts Depot" }
    assert_ticked @gears.order_lines + @belts.order_lines
    assert_ticked @bolts.order_lines, false
    within depot_card do
      assert_box "Tick all from Drive gears", :ticked
      assert_box "Tick all from Belts", :ticked
    end
    within(barn_card) { assert_box "Tick all from Hardware Barn", :clear }

    find("#buy_#{@gears.order_lines.first.id}").click
    within depot_card do
      assert_box "Tick all from Drive gears", :indeterminate
      assert_box "Tick all from Belts", :ticked
      assert_box "Tick all from Parts Depot", :indeterminate
    end
  end

  test "sorting keeps each request's items under its heading" do
    visit_to_buy

    within(depot_card) { find("[role=button]", text: "Estimate", exact_text: true).click }
    within depot_card do
      assert_equal [ [ "Drive gears", "Big gear", "Gear shaft", "Small gear" ], [ "Belts", "Short belt", "Long belt" ] ], request_blocks
    end
  end

  test "filtering by Request hides the other request's heading and the card box ticks only what shows" do
    visit_to_buy(tf: { "Request" => "Belts" })

    within depot_card do
      assert_no_text "Drive gears"
      assert_selector "tr.orders-to-buy-request", text: "Belts"
      tick "Tick all from Parts Depot"
    end
    assert_ticked @belts.order_lines
    assert_ticked @gears.order_lines, false
    within(depot_card) { assert_box "Tick all from Parts Depot", :ticked }
  end

  test "Due by filters by the day alone, with or without the ASAP badge" do
    @gears.edit!({ asap: true }, by: @world.requester)
    day = I18n.l(@gears.needed_by, format: :short)
    visit_to_buy(tf: { "Due by" => day })

    within depot_card do
      assert_text "ASAP"
      assert_equal [ "Drive gears", "Belts" ], request_blocks.map(&:first)
    end

    @belts.edit!({ needed_by: @gears.needed_by + 1 }, by: @world.teammate)
    visit_to_buy(tf: { "Due by" => day })
    within depot_card do
      assert_no_selector "tr.orders-to-buy-request", text: "Belts"
      assert_selector "tr.orders-to-buy-request", text: "Drive gears"
    end
  end

  private

  def visit_to_buy(**params)
    sign_in @world.buyer.user
    visit to_buy_orders_purchases_path(**params)
    assert_selector "h1", text: "To buy"
    # Stimulus connects controllers after the page loads.
    within_retries("select-all never connected") do
      evaluate_script(<<~JS)
        [ ...document.querySelectorAll("[data-controller~='select-all']") ].every((card) =>
          window.Stimulus?.getControllerForElementAndIdentifier(card, "select-all"))
      JS
    end
  end

  def depot_card
    find(".card", text: "Parts Depot", match: :first)
  end

  def barn_card
    find(".card", text: "Hardware Barn", match: :first)
  end

  # The shown rows of each request block: its heading's request title, then
  # its items' names, in the order on screen.
  def request_blocks
    all("tbody", visible: true).map do |body|
      heading = body.find("tr.orders-to-buy-request a", match: :first).text
      [ heading, *body.all("tr.orders-to-buy-line label").map(&:text) ]
    end
  end

  def tick(label)
    find("input[aria-label='#{label}']").click
  end

  def assert_ticked(lines, expected = true)
    ids = lines.map { |line| "buy_#{line.id}" }
    script = "arguments[0].map((id) => document.getElementById(id).checked)"
    within_retries("#{ids} should be ticked #{expected}") { evaluate_script(script, ids).all?(expected) }
  end

  def assert_box(label, state)
    expected = { ticked: [ true, false ], indeterminate: [ false, true ], clear: [ false, false ] }.fetch(state)
    box = find("input[aria-label='#{label}']")
    within_retries("#{label} should be #{state}") { [ box.checked?, box.evaluate_script("this.indeterminate") ] == expected }
  end

  # Retries the block until it's true, for up to Capybara's wait time.
  def within_retries(message)
    page.document.synchronize do
      raise Capybara::ExpectationNotMet, message unless yield
    end
    assert true
  end
end
