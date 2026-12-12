# Type and size limits on order, funding and inventory files, checked like
# avatars and ledger receipts (AttachmentValidator: types by their bytes and
# a size cap), and the places that take or show those files. See
# AttachmentLimits.
Rails.application.config.to_prepare do
  documents = { content_types: AttachmentLimits::DOCUMENT_TYPES, max_size: AttachmentLimits::DOCUMENT_MAX_SIZE }
  photos = { content_types: AttachmentValidator::IMAGE_TYPES, max_size: AttachmentLimits::PHOTO_MAX_SIZE }

  FundingSource.validates :documents, attachment: documents
  Purchase.validates :receipts, attachment: documents
  [ OrderDelivery, OrderLine, Item, ItemUnit, ItemUnitEvent ].each { |model| model.validates :photo, attachment: photos }

  OrderRequestsHelper.prepend(AttachmentLimits::OrderLinePhoto)
  Orders::RequestForm.prepend(AttachmentLimits::RequestFormPhotos)
  Orders::RecordPurchase.prepend(AttachmentLimits::PurchaseReceipts::Record)
  Orders::UpdatePurchase.prepend(AttachmentLimits::PurchaseReceipts::Update)
  Orders::RecordInLedger.prepend(AttachmentLimits::LedgerReceipts)
  Orders::FundingSourcesController.include(AttachmentLimits::FundingSourceDocuments)
  ItemUnit.prepend(AttachmentLimits::UnitCheckPhoto)
end
