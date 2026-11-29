require "test_helper"

class IncomingMailboxTest < ActionMailbox::TestCase
  PNG = Rails.root.join("app/assets/images/default_profile.png").binread.freeze
  PDF = "%PDF-1.4 a receipt\n".freeze

  setup { mailboxes(:one).update!(address: "receipts") }

  test "a message is stored with its allowed attachments" do
    receive_with_attachments("photo.png" => PNG, "receipt.pdf" => PDF)

    message = MailboxMessage.find_by!(subject: "Order receipt")
    assert_equal mailboxes(:one), message.mailbox
    assert_equal "Order receipt", message.subject
    assert_equal %w[photo.png receipt.pdf], message.attachments.map { |a| a.filename.to_s }.sort
    assert_equal %w[application/pdf image/png], message.attachments.map(&:content_type).sort
    assert_not_includes message.body, "not kept"
  end

  test "attachments of a type outside the allowed list are dropped and the message notes it" do
    receive_with_attachments(
      "photo.png" => PNG,
      "drawing.png" => %(<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>),
      "page.html" => "<html><script>alert(1)</script></html>"
    )

    message = MailboxMessage.find_by!(subject: "Order receipt")
    assert_equal %w[photo.png], message.attachments.map { |a| a.filename.to_s }
    assert_includes message.body, "Please find the receipt attached."
    assert_includes message.body, "drawing.png was not kept: its file type is not allowed"
    assert_includes message.body, "page.html was not kept: its file type is not allowed"
  end

  test "attachments named as an image or PDF whose bytes are of no known type are dropped" do
    receive_with_attachments("receipt.pdf" => PDF, "scan.png" => "not an image at all", "scan.pdf" => "not a pdf")

    message = MailboxMessage.find_by!(subject: "Order receipt")
    assert_equal %w[receipt.pdf], message.attachments.map { |a| a.filename.to_s }
    assert_includes message.body, "scan.png was not kept: its file type is not allowed"
    assert_includes message.body, "scan.pdf was not kept: its file type is not allowed"
  end

  test "a plain text attachment is kept by its name" do
    receive_with_attachments("notes.txt" => "Bring the receipts on Monday.")

    message = MailboxMessage.find_by!(subject: "Order receipt")
    assert_equal %w[text/plain], message.attachments.map(&:content_type)
  end

  test "text attachments are kept only when their name is a text file's" do
    receive_with_attachments(
      "notes.txt" => "\xEF\xBB\xBFBring the receipts on Monday.".b,
      "parts.csv" => "part,count\nbolt,4\n",
      "page.html" => "\xEF\xBB\xBF<html><script>alert(1)</script></html>".b,
      "script.ps1" => "// setup\nWrite-Host hello",
      "setup.exe" => "/* not a program */"
    )

    message = MailboxMessage.find_by!(subject: "Order receipt")
    assert_equal %w[notes.txt parts.csv], message.attachments.map { |a| a.filename.to_s }.sort
    %w[page.html script.ps1 setup.exe].each do |name|
      assert_includes message.body, "#{name} was not kept: its file type is not allowed"
    end
  end

  test "Office attachments are kept only when their bytes are a ZIP archive" do
    receive_with_attachments("minutes.docx" => docx, "invoice.docx" => "not a zip at all", "budget.xlsx" => %(   <svg xmlns="http://www.w3.org/2000/svg"/>))

    message = MailboxMessage.find_by!(subject: "Order receipt")
    assert_equal %w[minutes.docx], message.attachments.map { |a| a.filename.to_s }
    assert_includes message.body, "invoice.docx was not kept: its file type is not allowed"
    assert_includes message.body, "budget.xlsx was not kept: its file type is not allowed"
  end

  test "attachments over 10 MB are dropped and the message notes it" do
    receive_with_attachments("receipt.pdf" => PDF, "scan.pdf" => PDF + ("\0" * 10.megabytes))

    message = MailboxMessage.find_by!(subject: "Order receipt")
    assert_equal %w[receipt.pdf], message.attachments.map { |a| a.filename.to_s }
    assert_includes message.body, "scan.pdf was not kept: it is larger than 10 MB"
  end

  private

  def docx
    require "zip"
    Zip::OutputStream.write_buffer do |zip|
      zip.put_next_entry("[Content_Types].xml")
      zip.write(%(<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>))
      zip.put_next_entry("word/document.xml")
      zip.write(%(<?xml version="1.0"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"/>))
    end.string
  end

  def receive_with_attachments(files)
    receive_inbound_email_from_mail(to: "receipts@example.com", from: "vendor@example.com", subject: "Order receipt") do |mail|
      mail.header["X-Original-To"] = "receipts+orders@example.com"
      mail.text_part = Mail::Part.new(body: "Please find the receipt attached.")
      files.each { |name, bytes| mail.attachments[name] = { content: bytes } }
    end
  end
end
