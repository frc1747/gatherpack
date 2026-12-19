require "test_helper"
require "support/orders_world"

# An order line's photo is resized only when it was identified as an image
# type the app resizes; another stored file is linked, and an unsaved one
# isn't shown.
class OrderLinePhotoTest < ActionView::TestCase
  include OrdersWorld
  tests OrderRequestsHelper

  PNG = Rails.root.join("app/assets/images/default_profile.png").binread.freeze
  SVG = %(<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>).freeze
  GIF = "GIF89a\x01\x00\x01\x00\x00\x00\x00;".b.freeze

  setup do
    @world = build_orders_world
    @line = draft_request(@world).order_lines.sole
  end

  test "a stored PNG is shown resized" do
    store_photo(PNG, "part.png")

    assert_match %r{<img[^>]+src="[^"]*/representations/}, order_line_photo_thumbnail(@line)
  end

  test "a stored SVG is linked, never resized or shown inline" do
    store_photo(SVG, "part.svg")

    assert_equal "image/svg+xml", @line.photo.content_type
    html = order_line_photo_thumbnail(@line)
    assert_no_match "<img", html
    assert_no_match "/representations/", html
    assert_match %r{<a [^>]*href="[^"]*/blobs/[^"]*part\.svg"}, html
  end

  test "a stored image of a resizable type outside the allowed ones is linked" do
    store_photo(GIF, "part.gif")

    assert @line.photo.variable?
    html = order_line_photo_thumbnail(@line)
    assert_no_match "/representations/", html
    assert_match "Photo of Gear", html
  end

  test "a photo just refused isn't shown on the form shown again" do
    @line.photo.attach(io: StringIO.new(SVG), filename: "part.png", content_type: "image/png")

    assert_not @line.photo.attachment.persisted?
    assert_nil order_line_photo_thumbnail(@line)
  end

  private

  # Stores the file as one saved before photos were checked would be,
  # without the model's validation.
  def store_photo(bytes, filename)
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(bytes), filename: filename)
    ActiveStorage::Attachment.create!(record: @line, name: "photo", blob: blob)
    @line.reload
  end
end
