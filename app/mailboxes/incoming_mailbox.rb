class IncomingMailbox < ApplicationMailbox
  MAX_ATTACHMENT_SIZE = 10.megabytes

  # Types recognizable by their bytes: kept only when the bytes alone say so,
  # since the filename is as much the sender's choice as the declared type.
  BYTE_TYPES = (AttachmentValidator::IMAGE_TYPES + %w[application/pdf]).freeze

  # Types kept from inbound mail, identified from each attachment's bytes and
  # filename rather than the type the sender declared.
  ATTACHMENT_TYPES = (BYTE_TYPES + %w[
    text/plain
    text/csv
    application/vnd.openxmlformats-officedocument.wordprocessingml.document
    application/vnd.openxmlformats-officedocument.spreadsheetml.sheet
    application/vnd.openxmlformats-officedocument.presentationml.presentation
  ]).freeze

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
      content_type = Marcel::MimeType.for(StringIO.new(bytes), name: attachment.filename.to_s)
      content_type = Marcel::MimeType.for(StringIO.new(bytes)) if BYTE_TYPES.include?(content_type)
      reason = if bytes.bytesize > MAX_ATTACHMENT_SIZE
        "it is larger than #{MAX_ATTACHMENT_SIZE / 1.megabyte} MB"
      elsif ATTACHMENT_TYPES.exclude?(content_type)
        "its file type is not allowed"
      end

      { bytes: bytes, filename: attachment.filename, content_type: content_type, reason: reason }
    end
  end
end
