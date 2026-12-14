# The type and size limits on order, funding and inventory files: documents
# and receipts as ledger receipts, photos as avatars. AttachmentValidator
# checks them; config/initializers/attachment_limits.rb adds them to the
# models and to the places that take or show those files.
module AttachmentLimits
  DOCUMENT_TYPES = (AttachmentValidator::IMAGE_TYPES + %w[application/pdf]).freeze
  DOCUMENT_MAX_SIZE = 10.megabytes
  PHOTO_MAX_SIZE = 5.megabytes

  # A new model with the files attached and only its limits on attribute
  # checked, so a form that attaches files after saving can refuse them
  # before it saves anything.
  #
  #   AttachmentLimits.check(OrderLine, :photo, upload).errors.full_messages
  def self.check(model, attribute, attachables)
    record = model.new
    record.public_send(attribute).attach(attachables)
    model.validators_on(attribute).grep(AttachmentValidator).each { |validator| validator.validate(record) }
    record
  end

  # Whether a stored file can be shown as a resized copy: it was identified
  # from its bytes as an image type the app resizes.
  def self.resizable?(attachment)
    attachment.attached? && attachment.attachment.persisted? && attachment.blob.identified? &&
      attachment.variable? && AttachmentValidator::IMAGE_TYPES.include?(attachment.content_type)
  end
end
