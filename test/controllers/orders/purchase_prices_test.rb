require "test_helper"
require "support/orders_world"

# Changing the price paid for each item on Edit order.
class Orders::PurchasePricesTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include OrdersWorld

  setup { @world = build_orders_world }

  test "Edit order lists the items with their current prices, and a new one shows on the order" do
    with_orders(@world) do
      order_request = approved_request(@world, lines: [ { description: "Gear", price: 10, quantity: 2 } ])
      line = order_request.order_lines.first
      purchase = buy(@world, [ line ], prices: { line.id => 1100 })
      sign_in @world.buyer.user

      get edit_orders_purchase_url(purchase)
      assert_select "#purchase_price_items", text: /Gear/
      assert_select "input[name='prices[#{line.id}]'][value='11.00']"

      patch orders_purchase_url(purchase), params: { purchase: { note: "" }, prices: { line.id => "12.50" } }

      assert_redirected_to orders_purchase_url(purchase)
      assert_equal 1250, line.reload.actual_unit_price_cents
      follow_redirect!
      assert_select "#purchase_lines", text: /\$12\.50/
    end
  end

  test "a received item's price can still be changed" do
    with_orders(@world) do
      order_request = approved_request(@world)
      line = order_request.order_lines.first
      purchase = buy(@world, [ line ])
      line.reload.record_delivery!(by: @world.requester, quantity: 1)
      sign_in @world.buyer.user

      get edit_orders_purchase_url(purchase)
      assert_select "input[name='prices[#{line.id}]']"

      patch orders_purchase_url(purchase), params: { purchase: { note: "" }, prices: { line.id => "9.75" } }

      assert_equal 975, line.reload.actual_unit_price_cents
      assert line.received?
    end
  end

  test "a blank price is refused at its box and nothing saves" do
    with_orders(@world) do
      order_request = approved_request(@world)
      line = order_request.order_lines.first
      purchase = buy(@world, [ line ])
      sign_in @world.buyer.user

      patch orders_purchase_url(purchase), params: { purchase: { vendor_order_number: "A-9" }, prices: { line.id => "" } }

      assert_response :unprocessable_content
      assert_select "input.is-invalid[name='prices[#{line.id}]']"
      assert_select ".invalid-feedback", text: "Price each can't be blank"
      assert_nil purchase.reload.vendor_order_number
      assert_equal 1000, line.reload.actual_unit_price_cents
    end
  end

  test "an item bought with no price leaves its box empty and doesn't block other changes" do
    with_orders(@world) do
      order_request = approved_request(@world, lines: [ { description: "Mystery part" } ])
      line = order_request.order_lines.first
      purchase = buy(@world, [ line ])
      sign_in @world.buyer.user

      get edit_orders_purchase_url(purchase)
      assert_select "input[name='prices[#{line.id}]']:not([value])"

      patch orders_purchase_url(purchase), params: { purchase: { tracking_url: "https://track.example/9" }, prices: { line.id => "" } }

      assert_redirected_to orders_purchase_url(purchase)
      assert_equal "https://track.example/9", purchase.reload.tracking_url
      assert_nil line.reload.actual_unit_price_cents
    end
  end

  test "a negative, malformed, non-numeric or too large price is refused at its box and nothing saves" do
    with_orders(@world) do
      order_request = approved_request(@world)
      line = order_request.order_lines.first
      purchase = buy(@world, [ line ])
      sign_in @world.buyer.user

      {
        "-5" => "Price each must be greater than or equal to 0",
        "12.50.00" => "Price each is not a number",
        "abc" => "Price each is not a number",
        "$" => "Price each is not a number",
        "-" => "Price each is not a number",
        "1e900000000" => "Price each is not a number",
        "100000000" => "Price each must be less than or equal to $21,474,836.47"
      }.each do |typed, message|
        patch orders_purchase_url(purchase), params: { purchase: { vendor_order_number: "A-9" }, prices: { line.id => typed } }

        assert_response :unprocessable_content, typed
        assert_select "input.is-invalid[name='prices[#{line.id}]'][value=?]", typed
        assert_select ".invalid-feedback", text: message
        assert_nil purchase.reload.vendor_order_number
        assert_equal 1000, line.reload.actual_unit_price_cents
      end
    end
  end

  test "a price typed with a dollar sign and commas, or a leading dot, is read as dollars" do
    with_orders(@world) do
      line = approved_request(@world).order_lines.first
      purchase = buy(@world, [ line ])
      sign_in @world.buyer.user

      { "$1,299.50" => 129_950, ".99" => 99 }.each do |typed, cents|
        patch orders_purchase_url(purchase), params: { purchase: { note: "" }, prices: { line.id => typed } }

        assert_redirected_to orders_purchase_url(purchase)
        assert_equal cents, line.reload.actual_unit_price_cents, typed
      end
    end
  end

  test "an item cancelled after purchase is listed and its price changes without re-approval" do
    with_orders(@world, orders_price_tolerance: "10%, 25") do
      order_request = approved_request(@world, lines: [ { description: "Gear", price: 100 }, { description: "Belt", price: 20 } ])
      gear, belt = order_request.order_lines.to_a
      purchase = buy(@world, [ gear, belt ])
      gear.reload.cancel!(by: @world.buyer, reason: "Discontinued")
      sign_in @world.buyer.user

      get edit_orders_purchase_url(purchase)
      assert_select "#purchase_price_items", text: /Gear/
      assert_select "input[name='prices[#{gear.id}]'][value='100.00']"

      patch orders_purchase_url(purchase), params: { purchase: { note: "" }, prices: { gear.id => "300" } }

      assert_redirected_to orders_purchase_url(purchase)
      assert_equal 30_000, gear.reload.actual_unit_price_cents
      assert gear.cancelled?
      assert belt.reload.ordered?
      assert_not order_request.events.exists?(action: "reapproval_needed")
    end
  end

  test "prices for items on another order are ignored" do
    with_orders(@world) do
      purchase = buy(@world, approved_request(@world).order_lines.to_a)
      other = approved_request(@world).order_lines.first
      buy(@world, [ other ])
      sign_in @world.buyer.user

      patch orders_purchase_url(purchase), params: { purchase: { note: "" }, prices: { other.id => "99" } }

      assert_redirected_to orders_purchase_url(purchase)
      assert_equal 1000, other.reload.actual_unit_price_cents
    end
  end
end
