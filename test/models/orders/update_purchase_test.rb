require "test_helper"
require "support/orders_world"

class Orders::UpdatePurchaseTest < ActiveSupport::TestCase
  include OrdersWorld

  setup { @world = build_orders_world }

  test "a changed price updates its line, goes on its request's timeline and moves the funding source's spent total" do
    with_orders(@world) do
      source = FundingSource.create!(team: @world.robotics, name: "Build budget")
      order_request = approved_request(@world, funding_source: source,
        lines: [ { description: "Gear", price: 10, quantity: 3 }, { description: "Belt", price: 20 } ])
      gear, belt = order_request.order_lines.to_a
      purchase = buy(@world, [ gear, belt ])
      spent = source.reload.spent_cents

      assert_difference -> { order_request.events.where(action: "edited").count }, 1 do
        assert update(purchase, prices: { gear.id => 1250, belt.id => 2000 })
      end

      assert_equal 1250, gear.reload.actual_unit_price_cents
      assert_equal 2000, belt.reload.actual_unit_price_cents
      event = order_request.events.where(action: "edited").last
      assert_equal gear, event.order_line
      assert_equal [ 1000, 1250 ], event.field_changes["actual_unit_price_cents"]
      assert_equal "Price from Corner Store", event.comment
      assert_equal spent + (250 * 3), FundingSource.find(source.id).spent_cents
    end
  end

  test "a price that doesn't change logs nothing" do
    with_orders(@world) do
      order_request = approved_request(@world)
      purchase = buy(@world, order_request.order_lines.to_a)

      assert_no_difference -> { OrderRequestEvent.count } do
        assert update(purchase, prices: { order_request.order_lines.first.id => 1000 })
      end
    end
  end

  test "a rise past the price tolerance sends the line back for re-approval; a drop doesn't" do
    with_orders(@world, orders_price_tolerance: "10%, 25") do
      order_request = approved_request(@world, lines: [ { description: "Gear", price: 100 } ])
      line = order_request.order_lines.first
      purchase = buy(@world, [ line ])

      assert update(purchase, prices: { line.id => 5000 })
      assert line.reload.ordered?
      assert_not order_request.events.exists?(action: "reapproval_needed")

      assert update(purchase, prices: { line.id => 20_000 })
      assert line.reload.needs_reapproval?
      assert order_request.events.exists?(action: "reapproval_needed")
    end
  end

  test "a received line's price changes without sending it back for re-approval, and its entry says how far over it is" do
    with_orders(@world, orders_price_tolerance: "10%, 25") do
      order_request = approved_request(@world, lines: [ { description: "Gear", price: 100, quantity: 2 } ])
      line = order_request.order_lines.first
      purchase = buy(@world, [ line ])
      line.reload.record_delivery!(by: @world.requester, quantity: 2)

      assert update(purchase, prices: { line.id => 20_000 })
      assert_equal 20_000, line.reload.actual_unit_price_cents
      assert line.received?
      assert_not order_request.events.exists?(action: "reapproval_needed")
      assert_equal "Price from Corner Store; over the approved price by $200.00",
        order_request.events.where(action: "edited").last.comment
    end
  end

  test "a received line's note gives this edit's rise, not its distance from the estimate" do
    with_orders(@world, orders_price_tolerance: "10%, 25") do
      order_request = approved_request(@world, lines: [ { description: "Gear", price: 100 } ])
      line = order_request.order_lines.first
      purchase = buy(@world, [ line ], prices: { line.id => 5000 })
      line.reload.record_delivery!(by: @world.requester, quantity: 1)

      assert update(purchase, prices: { line.id => 20_000 })
      assert_equal "Price from Corner Store; over the approved price by $150.00",
        order_request.events.where(action: "edited").last.comment
    end
  end

  test "a received line whose rise didn't take the request past the tolerance gets no note" do
    with_orders(@world, orders_price_tolerance: "10%, 25") do
      order_request = approved_request(@world, lines: [ { description: "Gear", price: 100 }, { description: "Belt", price: 100 } ])
      gear, belt = order_request.order_lines.to_a
      purchase = buy(@world, [ gear, belt ], prices: { gear.id => 5000 })
      gear.reload.record_delivery!(by: @world.requester, quantity: 1)

      assert update(purchase, prices: { gear.id => 8000, belt.id => 20_000 })

      assert belt.reload.needs_reapproval?
      assert gear.reload.received?
      comments = order_request.events.where(action: "edited").pluck(:order_line_id, :comment).to_h
      assert_equal "Price from Corner Store", comments[gear.id]
      assert_equal "Price from Corner Store", comments[belt.id]
    end
  end

  test "a received line's rise offset by an open line's drop gets no note" do
    with_orders(@world, orders_price_tolerance: "10%, 25") do
      order_request = approved_request(@world, lines: [ { description: "Gear", price: 100 }, { description: "Belt", price: 100 } ])
      gear, belt = order_request.order_lines.to_a
      purchase = buy(@world, [ gear, belt ])
      gear.reload.record_delivery!(by: @world.requester, quantity: 1)

      assert update(purchase, prices: { gear.id => 14_000, belt.id => 5000 })

      assert belt.reload.ordered?
      comments = order_request.events.where(action: "edited").pluck(:order_line_id, :comment).to_h
      assert_equal "Price from Corner Store", comments[gear.id]
      assert_not order_request.events.exists?(action: "reapproval_needed")
    end
  end

  test "a received line's rise within the tolerance gets the plain entry" do
    with_orders(@world, orders_price_tolerance: "10%, 25") do
      order_request = approved_request(@world, lines: [ { description: "Gear", price: 100 } ])
      line = order_request.order_lines.first
      purchase = buy(@world, [ line ])
      line.reload.record_delivery!(by: @world.requester, quantity: 1)

      assert update(purchase, prices: { line.id => 10_500 })
      assert_equal "Price from Corner Store", order_request.events.where(action: "edited").last.comment
    end
  end

  test "a line bought with no price can stay without one while the rest of the order saves" do
    with_orders(@world) do
      order_request = approved_request(@world, lines: [ { description: "Mystery part" } ])
      line = order_request.order_lines.first
      purchase = buy(@world, [ line ])
      assert_nil line.reload.actual_unit_price_cents

      assert_no_difference -> { OrderRequestEvent.count } do
        assert update(purchase, { "tracking_url" => "https://track.example/9" }, prices: { line.id => nil })
      end
      assert_equal "https://track.example/9", purchase.reload.tracking_url
      assert_nil line.reload.actual_unit_price_cents
    end
  end

  test "a blank or negative price is refused with a field error and nothing saves" do
    with_orders(@world) do
      order_request = approved_request(@world, lines: [ { description: "Gear", price: 10 }, { description: "Belt", price: 20 } ])
      gear, belt = order_request.order_lines.to_a
      purchase = buy(@world, [ gear, belt ])

      assert_no_difference -> { OrderRequestEvent.count } do
        assert_not update(purchase, { "vendor_order_number" => "A-9" }, prices: { gear.id => nil, belt.id => -100 })
      end

      assert_equal [ "can't be blank" ], purchase.errors[Orders::UpdatePurchase.price_error_key(gear)]
      assert_equal [ "must be greater than or equal to 0" ], purchase.errors[Orders::UpdatePurchase.price_error_key(belt)]
      assert_nil purchase.reload.vendor_order_number
      assert_equal 1000, gear.reload.actual_unit_price_cents
      assert_equal 2000, belt.reload.actual_unit_price_cents
    end
  end

  private

  def update(purchase, attributes = {}, prices: {})
    Orders::UpdatePurchase.new(purchase, attributes, by: @world.buyer, prices: prices).call
  end
end
