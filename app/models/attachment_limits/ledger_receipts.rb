module AttachmentLimits
  # Prepended onto Orders::RecordInLedger. A receipt the ledger entry
  # refuses fails the recording with the entry's message, instead of the
  # entry being saved without it. A purchase's stored receipts are under the
  # same limits as ledger receipts, so this only happens to files stored
  # before those limits.
  module LedgerReceipts
    private

    def copy_receipts(entry)
      super
      return if entry.errors.empty?

      raise Orders::Refused, "This order's receipts can't go in the ledger: #{entry.errors.full_messages.to_sentence}"
    end
  end
end
