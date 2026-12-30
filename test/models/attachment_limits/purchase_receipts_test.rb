require "test_helper"
require "support/orders_world"

# A purchase's receipts are checked after the purchase's own refusals, so a
# buyer who can't record it hears that first.
class AttachmentLimits::PurchaseReceiptsTest < ActiveSupport::TestCase
  include OrdersWorld

  HTML = "<html><body><script>alert(1)</script></body></html>".freeze

  setup { @world = build_orders_world }

  test "someone who doesn't buy for the team gets that refusal, not the receipt's" do
    with_orders(@world) do
      line = approved_request(@world).order_lines.sole
      receipt = Rack::Test::UploadedFile.new(StringIO.new(HTML), "application/pdf", true, original_filename: "receipt.pdf")

      error = assert_raises(Orders::Refused) do
        Orders::RecordPurchase.new(buyer: @world.requester, lines: [ line ], receipts: [ receipt ]).call
      end
      assert_match "which you don't buy for", error.message
    end
  end

  test "a line already on an order is refused before the receipt" do
    with_orders(@world) do
      line = approved_request(@world).order_lines.sole
      buy(@world, [ line ])
      receipt = Rack::Test::UploadedFile.new(StringIO.new(HTML), "application/pdf", true, original_filename: "receipt.pdf")

      error = assert_raises(Orders::Refused) do
        Orders::RecordPurchase.new(buyer: @world.buyer, lines: [ line ], receipts: [ receipt ]).call
      end
      assert_match "already on an order", error.message
    end
  end

  test "a buyer's refused receipt refuses the purchase with its message" do
    with_orders(@world) do
      line = approved_request(@world).order_lines.sole
      receipt = Rack::Test::UploadedFile.new(StringIO.new(HTML), "application/pdf", true, original_filename: "receipt.pdf")

      error = assert_raises(ActiveRecord::RecordInvalid) do
        Orders::RecordPurchase.new(buyer: @world.buyer, lines: [ line ], receipts: [ receipt ]).call
      end
      assert_includes error.record.errors.full_messages, "Receipts must be a PNG, JPEG, WEBP or PDF file"
      assert line.reload.approved?
    end
  end
end
