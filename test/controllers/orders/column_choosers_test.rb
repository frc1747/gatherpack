require "test_helper"
require "support/orders_world"

# The Columns chooser (BL-075) on the order tables.
class Orders::ColumnChoosersTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include OrdersWorld

  setup { @world = build_orders_world }

  test "each order table carries the column chooser and its key" do
    with_orders(@world) do
      source = FundingSource.create!(team: @world.robotics, name: "Parts Fund", kind: :general)
      approved_request(@world)
      sign_in @world.admin.user

      {
        orders_report_url("open") => "orders-report",
        report_orders_funding_source_url(source) => "orders-funding-report",
        to_buy_orders_purchases_url => "orders-to-buy",
        orders_funding_sources_url => "orders-funding-sources",
        orders_vendors_url => "orders-vendors"
      }.each do |url, key|
        get url
        assert_response :success, url
        assert_select "[data-controller~=column-chooser][data-column-chooser-key-value=?] table", key
      end
    end
  end

  test "Requested by is a To buy column that can be hidden" do
    with_orders(@world) do
      approved_request(@world)
      sign_in @world.buyer.user

      get to_buy_orders_purchases_url
      assert_select "[data-column-chooser-key-value=orders-to-buy] th:not([data-column-chooser-fixed])", "Requested by"
    end
  end

  test "the purchase tables carry the column chooser and their keys" do
    with_orders(@world) do
      order_request = approved_request(@world, lines: [ { description: "Gear", price: 10 }, { description: "Belt", price: 5 } ])
      gear, belt = order_request.order_lines.to_a
      purchase = buy(@world, [ gear ], vendor: @world.preferred_vendor)
      sign_in @world.buyer.user

      {
        new_orders_purchase_url(line_ids: [ belt.id ]) => "orders-purchase-new",
        orders_purchase_url(purchase) => "orders-purchase",
        orders_request_url(order_request) => "orders-request-purchase"
      }.each do |url, key|
        get url
        assert_response :success, url
        assert_select "[data-controller~=column-chooser][data-column-chooser-key-value=?] table thead th", key, { minimum: 1 }
      end
    end
  end

  test "the order line tables sort and filter by their headings, except Record purchase and the actions" do
    with_orders(@world) do
      order_request = approved_request(@world, lines: [ { description: "Gear", price: 10 }, { description: "Belt", price: 5 } ])
      gear, belt = order_request.order_lines.to_a
      purchase = buy(@world, [ gear ], vendor: @world.preferred_vendor)
      sign_in @world.buyer.user
      wrapper = "[data-controller~=column-chooser][data-controller~=table-filter][data-column-chooser-key-value=?]"

      get to_buy_orders_purchases_url
      assert_select "#{wrapper}:not([data-table-filter=off]) table", "orders-to-buy"
      assert_select "thead th:last-child", ""
      assert_select "td[data-filter-value=?] a", order_request.display_title

      get new_orders_purchase_url(line_ids: [ belt.id ])
      assert_select "#{wrapper}[data-table-filter=off] table", "orders-purchase-new"

      get orders_purchase_url(purchase)
      assert_select "#{wrapper}:not([data-table-filter=off]) table#purchase_lines", "orders-purchase"
      assert_select "#purchase_lines thead th:last-child", ""
      assert_select "#purchase_lines th[data-column-chooser-fixed]", "Price each"
      assert_select "#purchase_lines td[data-filter-value=?] a", order_request.display_title

      get orders_request_url(order_request)
      assert_select "#buyer_line_actions #{wrapper}:not([data-table-filter=off]) table", "orders-request-purchase"
      assert_select "#buyer_line_actions th[data-table-filter-skip]", "Actions"
    end
  end
end
