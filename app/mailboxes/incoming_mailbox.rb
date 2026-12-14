class IncomingMailbox < ApplicationMailbox
  MAX_ATTACHMENT_SIZE = 10.megabytes

  # Types recognizable by their bytes: kept only when the bytes alone say so,
  # since the filename is as much the sender's choice as the declared type.
  BYTE_TYPES = (AttachmentValidator::IMAGE_TYPES + %w[application/pdf]).freeze

  # Office files are ZIP archives: kept only when the bytes alone are one.
  OFFICE_TYPES = %w[
    application/vnd.openxmlformats-officedocument.wordprocessingml.document
    application/vnd.openxmlformats-officedocument.spreadsheetml.sheet
    application/vnd.openxmlformats-officedocument.presentationml.presentation
  ].freeze

  # Text has no bytes of its own to go by (a BOM or "//" reads as text), so
  # it's kept only when the filename alone also says it's text.
  TEXT_TYPES = %w[text/plain text/csv].freeze

  # Types kept from inbound mail, identified from each attachment's bytes and
  # filename rather than the type the sender declared.
  ATTACHMENT_TYPES = (BYTE_TYPES + OFFICE_TYPES + TEXT_TYPES).freeze

  def process
    box = Mailbox.where(address: mail.header_fields.select { |x| x.name.downcase == "x-original-to" }.first.value.split("@").first.split("+").first).first

    body_content = if mail.multipart?
      mail.text_part ? mail.text_part.decoded : mail.html_part&.decoded
    else
      mail.body.decoded
    end

    kept, dropped = attachment_files.partition { |file| file[:reason].nil? }
    notes = dropped.map { |file| "#{file[:filename]} was not kept: #{file[:reason]}." }

    message = MailboxMessage.create(
      mailbox: box,
      from: mail.from,
      subject: mail.subject,
      body: [ body_content, *notes ].compact.join("\n\n")
    )

    kept.each do |file|
      message.attachments.attach(io: StringIO.new(file[:bytes]), filename: file[:filename], content_type: file[:content_type])
    end
  end

  private

  def attachment_files
    mail.attachments.map do |attachment|
      bytes = attachment.decoded
      content_type = identify(bytes, attachment.filename.to_s)
      reason = if bytes.bytesize > MAX_ATTACHMENT_SIZE
        "it is larger than #{MAX_ATTACHMENT_SIZE / 1.megabyte} MB"
      elsif ATTACHMENT_TYPES.exclude?(content_type)
        "its file type is not allowed"
      end

      { bytes: bytes, filename: attachment.filename, content_type: content_type, reason: reason }
    end
  end

  # The filename helps only for types with no bytes of their own to go by
  # (text) or that share ZIP's (Office); the bytes must still agree.
  def identify(bytes, filename)
    by_name = Marcel::MimeType.for(StringIO.new(bytes), name: filename)
    by_bytes = Marcel::MimeType.for(StringIO.new(bytes))

    if BYTE_TYPES.include?(by_name)
      by_bytes
    elsif OFFICE_TYPES.include?(by_name)
      [ by_name, "application/zip" ].include?(by_bytes) ? by_name : by_bytes
    elsif TEXT_TYPES.include?(by_name)
      Marcel::MimeType.for(name: filename)
    else
      by_name
    end
  end
end
