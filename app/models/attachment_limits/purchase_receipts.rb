module AttachmentLimits
  # Orders::RecordPurchase and Orders::UpdatePurchase attach receipts to a
  # purchase they have already saved, where a refused one would be left off
  # without a word. These check the receipts first and refuse the change the
  # way each form shows a refused purchase.
  module PurchaseReceipts
    # Prepended onto Orders::RecordPurchase: after its own checks of the
    # buyer and the lines, so those refusals come first.
    module Record
      private

      def check(lines)
        super
        check = AttachmentLimits.check(Purchase, :receipts, receipts) if receipts.any?
        raise ActiveRecord::RecordInvalid, check if check&.errors&.any?
      end
    end

    # Prepended onto Orders::UpdatePurchase. The purchase's own errors show
    # with the receipts'.
    module Update
      def call
        check = AttachmentLimits.check(Purchase, :receipts, receipts) if receipts.any?
        return super unless check&.errors&.any?

        purchase.assign_attributes(attributes)
        purchase.validate
        check.errors.each { |error| purchase.errors.add(:receipts, error.message) }
        false
      end
    end
  end
end
