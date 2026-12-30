require "application_system_test_case"
require "support/orders_world"

class OrdersEditPurchaseTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers
  include OrdersWorld

  setup do
    # The app builds URLs for localhost; browse there so redirects stay on-host.
    Capybara.app_host = "http://localhost"
    Capybara.always_include_port = true
    @world = build_orders_world
    @restore = apply_orders_settings(orders_settings(@world))
    Orders::Current.reset
  end

  teardown do
    Capybara.app_host = nil
    @restore&.call
    Orders::Current.reset
  end

  test "a buyer changes the price paid for an item when the invoice comes" do
    order_request = approved_request(@world, lines: [ { description: "Gear", price: 10, quantity: 2 }, { description: "Belt", price: 20 } ])
    gear, belt = order_request.order_lines.to_a
    purchase = buy(@world, [ gear, belt ])
    belt.reload.record_delivery!(by: @world.requester, quantity: 1)

    sign_in @world.buyer.user
    visit orders_purchase_path(purchase)
    click_on "Edit"

    assert_text "Edit order"
    within "#purchase_price_items" do
      assert_field "Price each for Gear", with: "10.00"
      assert_field "Price each for Belt", with: "20.00"
      fill_in "Price each for Gear", with: "11.25"
      fill_in "Price each for Belt", with: "18.50"
    end
    click_on "Save"

    assert_text "Order updated."
    within "#purchase_lines" do
      assert_text "$11.25"
      assert_text "$18.50"
    end
    assert_equal 1125, gear.reload.actual_unit_price_cents
    assert_equal 1850, belt.reload.actual_unit_price_cents
    assert belt.received?
  end
end
