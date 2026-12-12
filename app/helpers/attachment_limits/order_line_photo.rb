module AttachmentLimits
  # Prepended onto OrderRequestsHelper. A line's photo is resized only when
  # it was identified from its bytes as an image type the app resizes.
  # Another stored file is linked instead, and one not saved (on a form shown
  # again after a refused upload) isn't shown.
  module OrderLinePhoto
    def order_line_photo_thumbnail(line)
      photo = line.photo
      return super if AttachmentLimits.resizable?(photo)
      return unless photo.attached? && photo.attachment.persisted?

      link_to "Photo of #{line.display_name}", rails_blob_path(photo), target: "_blank", rel: "noopener"
    end
  end
end
