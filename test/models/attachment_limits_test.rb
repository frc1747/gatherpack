require "test_helper"

# Order, funding and inventory files are checked like avatars and ledger
# receipts: allowed types by their bytes, and a size cap.
class AttachmentLimitsTest < ActiveSupport::TestCase
  PNG = Rails.root.join("app/assets/images/default_profile.png").binread.freeze
  PDF = <<~PDF.freeze
    %PDF-1.4
    1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj
    2 0 obj << /Type /Pages /Kids [ 3 0 R ] /Count 1 >> endobj
    3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [ 0 0 612 792 ] >> endobj
    trailer << /Root 1 0 R >>
    %%EOF
  PDF
  HTML = "<html><body><script>alert(1)</script></body></html>".freeze

  DOCUMENTS = { FundingSource => :documents, Purchase => :receipts }.freeze
  PHOTOS = { OrderDelivery => :photo, OrderLine => :photo, Item => :photo, ItemUnit => :photo, ItemUnitEvent => :photo }.freeze

  DOCUMENTS.each do |model, attribute|
    test "#{model.name}.#{attribute} refuses an HTML file" do
      assert_refused model, attribute, HTML, "page.png", "image/png", "must be a PNG, JPEG, WEBP or PDF file"
    end

    test "#{model.name}.#{attribute} refuses a file over 10 MB" do
      assert_refused model, attribute, PDF + ("\0" * 10.megabytes), "big.pdf", "application/pdf", "must be smaller than 10 MB"
    end

    test "#{model.name}.#{attribute} accepts a PNG and a PDF" do
      assert_accepted model, attribute, PNG, "scan.png", "image/png"
      assert_accepted model, attribute, PDF, "scan.pdf", "application/pdf"
    end
  end

  PHOTOS.each do |model, attribute|
    test "#{model.name}.#{attribute} refuses an HTML file" do
      assert_refused model, attribute, HTML, "photo.jpg", "image/jpeg", "must be a PNG, JPEG or WEBP file"
    end

    test "#{model.name}.#{attribute} refuses a PDF" do
      assert_refused model, attribute, PDF, "photo.pdf", "application/pdf", "must be a PNG, JPEG or WEBP file"
    end

    test "#{model.name}.#{attribute} refuses a file over 5 MB" do
      assert_refused model, attribute, PNG + ("\0" * 5.megabytes), "photo.png", "image/png", "must be smaller than 5 MB"
    end

    test "#{model.name}.#{attribute} accepts a PNG" do
      assert_accepted model, attribute, PNG, "photo.png", "image/png"
    end
  end

  private

  def assert_refused(model, attribute, bytes, filename, content_type, message)
    record = attached(model, attribute, bytes, filename, content_type)

    assert_includes record.errors[attribute], message
  end

  def assert_accepted(model, attribute, bytes, filename, content_type)
    record = attached(model, attribute, bytes, filename, content_type)

    assert_empty record.errors[attribute]
  end

  # Only the attachment's own errors matter here, so the record needn't be
  # otherwise valid.
  def attached(model, attribute, bytes, filename, content_type)
    record = model.new
    record.public_send(attribute).attach(io: StringIO.new(bytes), filename: filename, content_type: content_type)
    record.validate
    record
  end
end
