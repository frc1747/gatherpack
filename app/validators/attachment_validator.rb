# Checks the files being attached to an Active Storage attachment: their
# content type and their size. The type must be allowed both as Active Storage
# recorded it and as Marcel identifies it from the file's first bytes alone.
# Active Storage lets the declared type and the filename stand in when the
# bytes are of no type it knows, so a file declared "image/png" whose bytes
# aren't a PNG would pass on the recorded type alone. Allowed types must
# therefore be ones recognizable by their bytes (images, PDF), not text types.
#
#   validates :avatar, attachment: { content_types: AttachmentValidator::IMAGE_TYPES, max_size: 5.megabytes }
#
# Only files being attached are checked, so a record that already holds a
# file from before a limit was added can still be saved.
class AttachmentValidator < ActiveModel::EachValidator
  # Image types the app can resize. SVG is left out: it can carry scripts.
  IMAGE_TYPES = %w[image/png image/jpeg image/webp].freeze

  # How much of a file is read to identify it, as Active Storage does.
  IDENTIFY_BYTES = 4.kilobytes

  def check_validity!
    raise ArgumentError, ":content_types or :max_size is required" unless options[:content_types] || options[:max_size]
  end

  def validate_each(record, attribute, _value)
    new_uploads(record, attribute).each do |blob, attachable|
      if options[:content_types] && !allowed_type?(blob, attachable)
        add_error(record, attribute, "must be a #{type_names.to_sentence(two_words_connector: " or ", last_word_connector: " or ")} file")
      end

      if options[:max_size] && blob.byte_size > options[:max_size]
        add_error(record, attribute, "must be smaller than #{ActiveSupport::NumberHelper.number_to_human_size(options[:max_size])}")
      end
    end
  end

  private

  # Each new attachment's blob with what it was attached from (a file, an
  # upload, a blob or its signed id), in the order Active Storage built them.
  # A has-many attachment attached in several calls before saving carries the
  # earlier calls' files as unsaved blobs; their files are in pending_uploads.
  def new_uploads(record, attribute)
    change = record.attachment_changes[attribute.to_s]
    # Clearing an attachment (DeleteOne, DeleteMany) attaches nothing to check.
    pairs = if change.respond_to?(:attachments)
      pending = Array(change.try(:pending_uploads)).index_by(&:blob)
      change.attachments.zip(change.attachables).map do |attachment, attachable|
        [ attachment, pending[attachable]&.attachable || attachable ]
      end
    elsif change.respond_to?(:attachable)
      [ [ change.attachment, change.attachable ] ]
    else
      []
    end
    pairs.reject { |attachment, _| attachment.persisted? }.map { |attachment, attachable| [ attachment.blob, attachable ] }
  end

  def allowed_type?(blob, attachable)
    bytes = leading_bytes(blob, attachable)
    bytes && options[:content_types].include?(blob.content_type) &&
      options[:content_types].include?(Marcel::MimeType.for(StringIO.new(bytes)))
  end

  # A file not yet uploaded is read from what it's being attached from; one
  # already stored (a direct upload, an existing blob) from the storage service.
  def leading_bytes(blob, attachable)
    attachable = attachable.symbolize_keys[:io] if attachable.is_a?(Hash)
    attachable = attachable.tempfile if attachable.respond_to?(:tempfile)

    if attachable.respond_to?(:read)
      peek(attachable)
    elsif attachable.is_a?(Pathname)
      File.binread(attachable, IDENTIFY_BYTES) || ""
    elsif blob.byte_size.zero?
      ""
    else
      blob.service.download_chunk(blob.key, 0...IDENTIFY_BYTES)
    end
  rescue ActiveStorage::FileNotFoundError
    nil
  end

  def peek(io)
    io.rewind
    io.read(IDENTIFY_BYTES) || ""
  ensure
    io.rewind
  end

  def type_names
    options[:content_types].map { |type| type.split("/").last.upcase }
  end

  def add_error(record, attribute, message)
    record.errors.add(attribute, message) unless record.errors.added?(attribute, message)
  end
end
