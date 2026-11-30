module AttachmentLimits
  # Prepended onto Orders::RequestForm. A photo is checked with each item
  # before anything is saved, so a refused one names its item, and a photo
  # added to a saved item isn't left off without a word.
  module RequestFormPhotos
    private

    def check_entries
      super
      entries.reject(&:remove).each_with_index do |entry, index|
        next unless entry.photo

        AttachmentLimits.check(OrderLine, :photo, entry.photo).errors.full_messages.each do |message|
          errors << "Item #{index + 1}: #{message}"
        end
      end
    end
  end
end
