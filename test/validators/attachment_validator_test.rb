require "test_helper"

class AttachmentValidatorTest < ActiveSupport::TestCase
  PNG = Rails.root.join("app/assets/images/default_profile.png").binread.freeze
  PDF = "%PDF-1.4 a receipt\n".freeze
  SVG = %(<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>).freeze

  test "an avatar must be an image" do
    person = people(:one)
    person.avatar.attach(io: StringIO.new(PDF), filename: "avatar.pdf", content_type: "application/pdf")

    assert_not person.valid?
    assert_includes person.errors[:avatar], "must be a PNG, JPEG or WEBP file"
  end

  test "the content type checked is the one identified from the file, not the declared one" do
    person = people(:one)
    person.avatar.attach(io: StringIO.new(PDF), filename: "avatar.png", content_type: "image/png")

    assert_equal "application/pdf", person.avatar.blob.content_type
    assert_not person.valid?
  end

  test "SVG bytes declared as a PNG are refused as an avatar" do
    person = people(:one)
    person.avatar.attach(io: StringIO.new(SVG), filename: "avatar.png", content_type: "image/png")

    assert_not person.valid?
    assert_includes person.errors[:avatar], "must be a PNG, JPEG or WEBP file"
  end

  test "HTML bytes declared as a JPEG are refused as an avatar" do
    person = people(:one)
    person.avatar.attach(io: StringIO.new("<html><script>alert(1)</script></html>"), filename: "avatar.jpg", content_type: "image/jpeg")

    assert_not person.valid?
    assert_includes person.errors[:avatar], "must be a PNG, JPEG or WEBP file"
  end

  test "bytes of no known type declared as a PNG are refused as an avatar" do
    person = people(:one)
    person.avatar.attach(io: StringIO.new("not an image at all"), filename: "avatar.png", content_type: "image/png")

    assert_not person.valid?
    assert_includes person.errors[:avatar], "must be a PNG, JPEG or WEBP file"
  end

  test "a direct upload of SVG bytes declared as a PNG is refused as an avatar" do
    blob = ActiveStorage::Blob.create_before_direct_upload!(filename: "avatar.png", byte_size: SVG.bytesize, checksum: Digest::MD5.base64digest(SVG), content_type: "image/png")
    blob.upload_without_unfurling(StringIO.new(SVG))
    person = people(:one)
    person.avatar.attach(blob.signed_id)

    assert_not person.valid?
    assert_includes person.errors[:avatar], "must be a PNG, JPEG or WEBP file"
  end

  test "a direct upload of bytes of no known type declared as a PNG is refused as an avatar" do
    [ "not an image at all", %(   <svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"/>) ].each do |bytes|
      blob = ActiveStorage::Blob.create_before_direct_upload!(filename: "avatar.png", byte_size: bytes.bytesize, checksum: Digest::MD5.base64digest(bytes), content_type: "image/png")
      blob.upload_without_unfurling(StringIO.new(bytes))
      person = people(:one).reload
      person.avatar.attach(blob.signed_id)

      assert_equal "image/png", person.avatar.blob.content_type, "Active Storage keeps the declared type for bytes it doesn't know"
      assert_not person.valid?, "#{bytes.inspect} was accepted as a PNG avatar"
      assert_includes person.errors[:avatar], "must be a PNG, JPEG or WEBP file"
    end
  end

  test "an avatar over 5 MB is refused" do
    person = people(:one)
    person.avatar.attach(io: StringIO.new(PNG + ("\0" * 5.megabytes)), filename: "avatar.png")

    assert_not person.valid?
    assert_includes person.errors[:avatar], "must be smaller than 5 MB"
  end

  test "a PNG avatar is accepted" do
    person = people(:one)
    person.avatar.attach(io: StringIO.new(PNG), filename: "avatar.png")

    assert person.valid?, person.errors.full_messages.to_sentence
    assert person.save
  end

  test "a JPEG avatar is accepted, from a form or a direct upload" do
    # Made here, not in a constant: starting libvips before the test workers
    # fork leaves them hanging the next time they process an image.
    jpeg = Vips::Image.black(2, 2).jpegsave_buffer
    person = people(:one)
    assert person.avatar.attach(io: StringIO.new(jpeg), filename: "avatar.jpg", content_type: "image/jpeg"), person.errors.full_messages.to_sentence

    blob = ActiveStorage::Blob.create_before_direct_upload!(filename: "avatar.jpg", byte_size: jpeg.bytesize, checksum: Digest::MD5.base64digest(jpeg), content_type: "image/jpeg")
    blob.upload_without_unfurling(StringIO.new(jpeg))
    assert person.avatar.attach(blob.signed_id), person.errors.full_messages.to_sentence
    assert_equal "image/jpeg", person.reload.avatar.blob.content_type
  end

  test "an avatar, logo or receipts can be cleared" do
    [ nil, "" ].each do |empty|
      person = people(:one)
      assert person.avatar.attach(io: StringIO.new(PNG), filename: "avatar.png")

      assert person.update(avatar: empty), person.errors.full_messages.to_sentence
      assert_not person.reload.avatar.attached?
    end

    theme = Theme.instance
    theme.logo.attach(io: StringIO.new(PNG), filename: "logo.png")
    theme.logo = nil
    assert theme.save, theme.errors.full_messages.to_sentence

    entry = ledger_entries(:one)
    entry.receipts.attach(io: StringIO.new(PNG), filename: "receipt.png")
    assert entry.update(receipts: []), entry.errors.full_messages.to_sentence
  end

  test "a record holding a file from before the checks can still be saved" do
    person = people(:one)
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(PDF), filename: "avatar.pdf")
    ActiveStorage::Attachment.create!(record: person, name: "avatar", blob: blob)

    person.reload.first_name = "Alicia"

    assert person.save, person.errors.full_messages.to_sentence
  end

  test "receipts accept images and PDFs" do
    entry = ledger_entries(:one)
    entry.receipts.attach(io: StringIO.new(PDF), filename: "receipt.pdf")
    entry.receipts.attach(io: StringIO.new(PNG), filename: "receipt.png")

    assert entry.valid?, entry.errors.full_messages.to_sentence
    assert_equal 2, entry.reload.receipts.count
  end

  test "receipts attached in two calls before saving are both checked from their files" do
    entry = ledger_entries(:one)
    entry.remark = "Hardware store"
    entry.receipts.attach(io: StringIO.new(PNG), filename: "receipt.png")
    entry.receipts.attach(io: StringIO.new(PDF), filename: "receipt.pdf")

    assert entry.save, entry.errors.full_messages.to_sentence
    assert_equal %w[receipt.pdf receipt.png], entry.reload.receipts.map { |r| r.filename.to_s }.sort

    entry.remark = "Hardware store, again"
    entry.receipts.attach(io: StringIO.new(PNG), filename: "second.png")
    entry.receipts.attach(io: StringIO.new(%(<svg xmlns="http://www.w3.org/2000/svg"/>)), filename: "drawing.png", content_type: "image/png")

    assert_not entry.valid?, "an SVG attached in a second call before saving was accepted"
  end

  test "receipts stored before the checks can be kept while adding another" do
    entry = ledger_entries(:one)
    old = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("plain text"), filename: "notes.txt")
    ActiveStorage::Attachment.create!(record: entry, name: "receipts", blob: old)

    entry.reload.receipts = [ old.signed_id, { io: StringIO.new(PNG), filename: "receipt.png" } ]

    assert entry.save, entry.errors.full_messages.to_sentence
    assert_equal 2, entry.reload.receipts.count
  end

  test "receipts refuse other types and files over 10 MB" do
    entry = ledger_entries(:one)
    entry.receipts = [
      { io: StringIO.new("<html><script>alert(1)</script></html>"), filename: "receipt.html" },
      { io: StringIO.new(PDF + ("\0" * 10.megabytes)), filename: "big.pdf" }
    ]

    assert_not entry.valid?
    assert_includes entry.errors[:receipts], "must be a PNG, JPEG, WEBP or PDF file"
    assert_includes entry.errors[:receipts], "must be smaller than 10 MB"
  end

  test "a theme logo and icon must be images" do
    theme = Theme.instance
    theme.logo.attach(io: StringIO.new(%(<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>)), filename: "logo.svg")
    theme.pwa_icon.attach(io: StringIO.new(PDF), filename: "icon.png")

    assert_not theme.valid?
    assert_includes theme.errors[:logo], "must be a PNG, JPEG or WEBP file"
    assert_includes theme.errors[:pwa_icon], "must be a PNG, JPEG or WEBP file"
  end
end
