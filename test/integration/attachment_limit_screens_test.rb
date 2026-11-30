require "test_helper"
require "support/orders_world"
require "support/inventory_world"

# Every screen that takes an order, funding or inventory file shows the
# limits' message for a refused one, saves nothing with it, and never fails
# with an error page.
class AttachmentLimitScreensTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include OrdersWorld
  include InventoryWorld

  HTML = "<html><body><script>alert(1)</script></body></html>".freeze
  PHOTO_REFUSED = "Photo must be a PNG, JPEG or WEBP file".freeze
  RECEIPTS_REFUSED = "Receipts must be a PNG, JPEG, WEBP or PDF file".freeze

  setup { host! "localhost" }

  def html_upload(filename = "page.png", content_type = "image/png")
    Rack::Test::UploadedFile.new(StringIO.new(HTML), content_type, true, original_filename: filename)
  end

  # -- Orders -------------------------------------------------------------

  test "a new request with a refused photo is shown again with the item's message" do
    world = build_orders_world
    with_orders(world) do
      sign_in world.requester.user

      assert_no_difference -> { OrderRequest.count } do
        post orders_requests_url, params: { order_request: { lines: {
          "0" => { description: "Gear", quantity: "1", vendor_choice: "not_sure", photo: html_upload }
        } } }
      end
      assert_response :unprocessable_entity
      assert_match "Item 1: #{PHOTO_REFUSED}", flash[:alert]
    end
  end

  test "a refused photo added to a saved item is shown, not left off without a word" do
    world = build_orders_world
    with_orders(world) do
      order_request = draft_request(world)
      line = order_request.order_lines.sole
      sign_in world.requester.user

      patch orders_request_url(order_request), params: { order_request: { lines: {
        "0" => { id: line.id, description: "Gear", photo: html_upload }
      } } }
      assert_response :unprocessable_entity
      assert_match "Item 1: #{PHOTO_REFUSED}", flash[:alert]
      assert_not line.reload.photo.attached?
    end
  end

  test "recording a purchase with a refused receipt shows the form again and records nothing" do
    world = build_orders_world
    with_orders(world) do
      gear = approved_request(world, lines: [ { description: "Gear", price: 10, vendor_id: world.preferred_vendor.id } ]).order_lines.sole
      sign_in world.buyer.user

      assert_no_difference -> { Purchase.count } do
        post orders_purchases_url, params: { line_ids: [ gear.id ],
          purchase: { ordered_on: Date.current.iso8601, receipts: [ html_upload("receipt.pdf", "application/pdf") ] } }
      end
      assert_response :unprocessable_entity
      assert_select ".alert-danger", text: /#{RECEIPTS_REFUSED}/
      assert gear.reload.approved?
    end
  end

  test "adding a refused receipt to a purchase shows the form again" do
    world = build_orders_world
    with_orders(world) do
      purchase = buy(world, approved_request(world).order_lines.to_a)
      sign_in world.buyer.user

      patch orders_purchase_url(purchase), params: { purchase: { vendor_order_number: "A-9", receipts: [ html_upload ] } }
      assert_response :unprocessable_entity
      assert_match "must be a PNG, JPEG, WEBP or PDF file", response.body
      assert_not purchase.reload.receipts.attached?
      assert_nil purchase.vendor_order_number
    end
  end

  test "a delivery with a refused photo shows the dialog again" do
    world = build_orders_world
    with_orders(world) do
      order_request = approved_request(world, lines: [ { description: "Gear", price: 10 } ])
      buy(world, order_request.order_lines.to_a, vendor: world.preferred_vendor)
      line = order_request.order_lines.sole
      sign_in world.requester.user

      assert_no_difference -> { OrderDelivery.count } do
        post orders_request_line_deliveries_url(order_request, line), params: { order_delivery: {
          quantity: 1, received_on: Date.current.to_s, delivery_problem_kind_id: "", note: "", photo: html_upload
        } }
      end
      assert_response :unprocessable_entity
      assert_select ".alert-danger", text: /#{PHOTO_REFUSED}/
    end
  end

  test "a new funding source with a refused document is shown again and not saved" do
    world = build_orders_world
    with_orders(world) do
      sign_in world.funding_manager.user

      assert_no_difference -> { FundingSource.count } do
        post orders_funding_sources_url, params: { funding_source: {
          team_id: world.robotics.id, name: "Gift", kind: "general", documents: [ html_upload("letter.pdf", "application/pdf") ]
        } }
      end
      assert_response :unprocessable_entity
      assert_match "must be a PNG, JPEG, WEBP or PDF file", response.body
      assert_select "input[name='funding_source[name]'][value='Gift']"
    end
  end

  test "editing a funding source with a refused document is shown again and not saved" do
    world = build_orders_world
    with_orders(world) do
      source = FundingSource.create!(team: world.robotics, name: "Build Budget")
      sign_in world.funding_manager.user

      patch orders_funding_source_url(source), params: { funding_source: { name: "Renamed", documents: [ "", html_upload ] } }
      assert_response :unprocessable_entity
      assert_match "must be a PNG, JPEG, WEBP or PDF file", response.body
      assert_equal "Build Budget", source.reload.name
      assert_not source.documents.attached?
    end
  end

  test "someone who can't set up funding sources gets the usual refusal before any document is read" do
    world = build_orders_world
    with_orders(world) do
      sign_in world.requester.user

      assert_no_difference -> { FundingSource.count } do
        post orders_funding_sources_url, params: { funding_source: {
          team_id: world.robotics.id, name: "Gift", kind: "general", documents: [ "not-a-signed-id" ]
        } }
      end
      assert_response :redirect
      assert_equal "You are not allowed to do that", flash[:notice]
    end
  end

  test "someone who can't edit a funding source gets the usual refusal before any document is read" do
    world = build_orders_world
    with_orders(world) do
      source = FundingSource.create!(team: world.robotics, name: "Build Budget")
      sign_in world.requester.user

      patch orders_funding_source_url(source), params: { funding_source: { name: "Renamed", documents: [ "not-a-signed-id" ] } }
      assert_response :redirect
      assert_equal "You are not allowed to do that", flash[:notice]
      assert_equal "Build Budget", source.reload.name
    end
  end

  test "a funding source's own errors show with a refused document, new or edited" do
    world = build_orders_world
    with_orders(world) do
      source = FundingSource.create!(team: world.robotics, name: "Build Budget")
      sign_in world.funding_manager.user

      post orders_funding_sources_url, params: { funding_source: {
        team_id: world.robotics.id, name: "", kind: "general", documents: [ html_upload("letter.pdf", "application/pdf") ]
      } }
      assert_response :unprocessable_entity
      assert_match "can&#39;t be blank", response.body
      assert_match "must be a PNG, JPEG, WEBP or PDF file", response.body

      patch orders_funding_source_url(source), params: { funding_source: { name: "", team_id: world.art.id, documents: [ html_upload ] } }
      assert_response :unprocessable_entity
      assert_match "can&#39;t be blank", response.body
      assert_match "must be a PNG, JPEG, WEBP or PDF file", response.body
      # The form shows a team error only in its summary, so check the record it shows.
      assert_includes controller.instance_variable_get(:@funding_source).errors[:team], "isn't one you manage funding for"
      assert_equal "Build Budget", source.reload.name
    end
  end

  test "a purchase's own errors show with a refused receipt on the edit form" do
    world = build_orders_world
    with_orders(world) do
      purchase = buy(world, approved_request(world).order_lines.to_a)
      sign_in world.buyer.user

      patch orders_purchase_url(purchase), params: { purchase: { shipping: "-5", receipts: [ html_upload ] } }
      assert_response :unprocessable_entity
      assert_match "must be a PNG, JPEG, WEBP or PDF file", response.body
      # The form shows a shipping error only in its summary, so check the record it shows.
      assert_includes controller.instance_variable_get(:@purchase).errors[:shipping_cents], "must be greater than or equal to 0"
      assert_equal 0, purchase.reload.shipping_cents
    end
  end

  test "recording a purchase with nothing ticked says so before looking at a refused receipt" do
    world = build_orders_world
    with_orders(world) do
      sign_in world.buyer.user

      post orders_purchases_url, params: { line_ids: [],
        purchase: { ordered_on: Date.current.iso8601, receipts: [ html_upload("receipt.pdf", "application/pdf") ] } }
      assert_response :redirect
      assert_equal "Tick at least one item.", flash[:alert]
    end
  end

  # -- Inventory ----------------------------------------------------------

  test "an item with a refused photo is shown again, new or edited" do
    world = build_inventory_world
    with_inventory(world) do
      sign_in world.admin.user

      assert_no_difference -> { Item.count } do
        post inventory_items_path, params: { item: { team_id: world.club.id, name: "Nut", photo: html_upload } }
      end
      assert_response :unprocessable_entity
      assert_match "must be a PNG, JPEG or WEBP file", response.body

      patch inventory_item_path(world.screws), params: { item: { photo: html_upload } }
      assert_response :unprocessable_entity
      assert_match "must be a PNG, JPEG or WEBP file", response.body
      assert_not world.screws.reload.photo.attached?
    end
  end

  test "a unit with a refused photo is shown again" do
    world = build_inventory_world
    unit = tracked_item!(world, name: "Motor", units: 1).item_units.sole
    with_inventory(world) do
      sign_in world.admin.user

      patch inventory_unit_path(unit), params: { item_unit: { photo: html_upload } }
      assert_response :unprocessable_entity
      assert_match "must be a PNG, JPEG or WEBP file", response.body
      assert_not unit.reload.photo.attached?
    end
  end

  test "a check with a refused photo is turned away with the message and records nothing" do
    world = build_inventory_world
    unit = tracked_item!(world, name: "Motor", units: 1).item_units.sole
    with_inventory(world) do
      sign_in world.member.user

      assert_no_difference -> { ItemUnitEvent.count } do
        post check_inventory_unit_path(unit), params: { note: "Looks fine", photo: html_upload("unit.jpg", "image/jpeg") },
          headers: { "HTTP_REFERER" => "http://localhost/inventory/units/#{unit.id}/check" }
      end
      assert_response :redirect
      assert_equal PHOTO_REFUSED, flash[:alert]
    end
  end
end
