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
