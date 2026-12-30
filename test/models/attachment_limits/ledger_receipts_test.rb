require "test_helper"
require "support/orders_world"
require "support/orders_ledger_world"

# Recording a purchase in a ledger copies its receipts; one the ledger entry
# refuses fails the recording rather than being left off.
class AttachmentLimits::LedgerReceiptsTest < ActiveSupport::TestCase
  include OrdersWorld
  include OrdersLedgerWorld

  PNG = Rails.root.join("app/assets/images/default_profile.png").binread.freeze

  setup do
    @world = build_orders_world
    @ledger = orders_ledger(@world)
  end

  test "a purchase's PNG receipt is copied to the entry" do
    with_orders(@world) do
      purchase = buy(@world, approved_request(@world).order_lines.to_a)
      purchase.receipts.attach(io: StringIO.new(PNG), filename: "receipt.png", content_type: "image/png")

      entry = Orders::RecordInLedger.new(purchase, ledger: @ledger, by: @world.manager).call

      assert_equal [ "receipt.png" ], entry.receipts.map { |receipt| receipt.filename.to_s }
    end
  end

  test "a stored receipt the ledger refuses fails the recording with its message" do
    with_orders(@world) do
      purchase = buy(@world, approved_request(@world).order_lines.to_a)
      # Stored before receipts were checked, so without the validation.
      blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("<html><script>alert(1)</script></html>"), filename: "receipt.html")
      ActiveStorage::Attachment.create!(record: purchase, name: "receipts", blob: blob)
      purchase.reload

      error = assert_raises(Orders::Refused) do
        Orders::RecordInLedger.new(purchase, ledger: @ledger, by: @world.manager).call
      end
      assert_equal "This order's receipts can't go in the ledger: Receipts must be a PNG, JPEG, WEBP or PDF file", error.message
      assert_nil purchase.reload.ledger_entry
      assert_not LedgerEntry.where("metadata ->> 'purchase_id' = ?", purchase.id).exists?
    end
  end
end
