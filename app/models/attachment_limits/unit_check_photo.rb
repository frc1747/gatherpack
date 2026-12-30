module AttachmentLimits
  # Prepended onto ItemUnit. A check's photo is saved on its event, so a
  # refused photo is turned into Inventory::Refused, which the unit's pages
  # show as a message.
  module UnitCheckPhoto
    def check!(**)
      super
    rescue ActiveRecord::RecordInvalid => error
      raise unless error.record.is_a?(ItemUnitEvent) && error.record.errors.include?(:photo)

      raise Inventory::Refused, error.record.errors.full_messages_for(:photo).to_sentence
    end
  end
end
