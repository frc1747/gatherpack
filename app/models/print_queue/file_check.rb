# Checks an uploaded file by what's in it, before it's kept. The usual check
# (a content type from the file's first bytes) can't tell these apart: STEP
# and most STL files are recognized only as application/octet-stream, and
# 3MF only as a zip.
#
#   PrintQueue::FileCheck.call(upload, upload.original_filename)
#   # => :model (STL, 3MF, STEP), :extra (PNG, JPEG, WebP, PDF),
#   #    or a String saying what's wrong, fit to show
#
# Every file is treated as hostile. Only a few kilobytes are read, and at
# most MAX_LISTING_BYTES of a zip's listing, whatever sizes and counts the
# file claims. Nothing is unpacked.
module PrintQueue
  class FileCheck
    MAX_SIZE = 50.megabytes
    MODEL_EXTENSIONS = %w[.stl .3mf .step .stp].freeze
    EXTRA_TYPES = {
      ".png" => "image/png", ".jpg" => "image/jpeg", ".jpeg" => "image/jpeg", ".webp" => "image/webp", ".pdf" => "application/pdf"
    }.freeze
    CAD_EXTENSIONS = %w[
      .sldprt .sldasm .f3d .f3z .ipt .iam .prt .par .asm .catpart .catproduct .fcstd .3dm .skp .blend .scad
      .dwg .dxf .x_t .x_b .sat .igs .iges
    ].freeze
    # Anywhere in a name, so "plate.gcode.3mf" counts too.
    SLICED = /\.(?:b?gcode|gco)(?:\.|\z)/i

    SLICED_MESSAGE = "This file is already sliced for one printer. Upload the 3MF, STL or STEP instead.".freeze
    CAD_MESSAGE = "Export this as STEP, then upload that.".freeze
    TYPES_MESSAGE = "Upload an STL, 3MF or STEP file, or a PNG, JPEG, WebP or PDF to go with one.".freeze
    TOO_BIG_MESSAGE = "This file is too big. The limit is 50 MB.".freeze
    EMPTY_MESSAGE = "This file is empty.".freeze

    HEAD_BYTES = 4.kilobytes
    BINARY_STL_HEADER = 84
    BINARY_STL_TRIANGLE = 50

    # A 3MF holds a handful of files (a project with many plates, a few
    # hundred), so a listing past these isn't one worth reading.
    MAX_ENTRIES = 5_000
    MAX_LISTING_BYTES = 1.megabyte
    ZIP_END = "PK\x05\x06".b.freeze
    ZIP64_LOCATOR = "PK\x06\x07".b.freeze
    ZIP64_END = "PK\x06\x06".b.freeze
    ZIP_ENTRY = "PK\x01\x02".b.freeze
    ZIP_END_BYTES = 22
    ZIP64_LOCATOR_BYTES = 20
    ZIP64_END_BYTES = 56
    ZIP_ENTRY_BYTES = 46
    MAX_ZIP_COMMENT = 65_535
    MODEL_PART = %r{\A/?3D/.+\.model\z}i

    def self.call(io_or_path, filename)
      return File.open(io_or_path, "rb") { |file| new(file, filename).call } if io_or_path.is_a?(String) || io_or_path.is_a?(Pathname)

      io = io_or_path.respond_to?(:tempfile) ? io_or_path.tempfile : io_or_path
      begin
        new(io, filename).call
      ensure
        io.rewind
      end
    end

    def initialize(io, filename)
      @io = io
      @filename = filename.to_s.scrub("").strip
      @extension = File.extname(@filename).downcase
      @size = io.size
    end

    def call
      return SLICED_MESSAGE if @filename.match?(SLICED)
      return CAD_MESSAGE if CAD_EXTENSIONS.include?(@extension)
      return TYPES_MESSAGE unless MODEL_EXTENSIONS.include?(@extension) || EXTRA_TYPES.key?(@extension)
      return EMPTY_MESSAGE if @size.zero?
      return TOO_BIG_MESSAGE if @size > MAX_SIZE

      case @extension
      when ".stl" then stl? ? :model : unreadable("an STL")
      when ".step", ".stp" then step? ? :model : unreadable("a STEP")
      when ".3mf" then check_3mf
      else extra? ? :extra : unreadable("a #{@extension.delete_prefix(".").upcase}")
      end
    end

    private

    def unreadable(type)
      "This doesn't look like #{type} file. Export it again, then upload that."
    end

    def read(offset, length)
      @io.seek(offset)
      @io.read(length).to_s.b
    end

    def head
      @head ||= read(0, HEAD_BYTES)
    end

    # The length test comes first: many binary files start with "solid" too.
    def stl?
      binary_stl? || text_stl?
    end

    def binary_stl?
      return false if @size <= BINARY_STL_HEADER

      triangles = head.byteslice(80, 4).unpack1("V")
      @size == BINARY_STL_HEADER + BINARY_STL_TRIANGLE * triangles
    end

    # "solid", a first triangle, and an end that wasn't cut off.
    def text_stl?
      return false if head.include?("\0")

      head.match?(/\A\s*solid\b/i) && head.match?(/^\s*facet\s+normal\s/i) &&
        read([ @size - HEAD_BYTES, 0 ].max, HEAD_BYTES).match?(/^\s*endsolid\b/i)
    end

    def step?
      head.start_with?("ISO-10303-21;")
    end

    def extra?
      Marcel::MimeType.for(StringIO.new(head)) == EXTRA_TYPES.fetch(@extension)
    end

    def check_3mf
      names = zip_names
      return unreadable("a 3MF") if names.nil?
      return SLICED_MESSAGE if names.any? { |name| name.match?(SLICED) }

      names.any? { |name| name.match?(MODEL_PART) } ? :model : unreadable("a 3MF")
    end

    # The names in the zip's listing, or nil when it isn't a zip whose
    # listing is whole and of a sensible size. rubyzip builds an object for
    # each entry a listing claims before a caller can look at it, so the
    # listing is read here, within limits.
    def zip_names
      count, bytes, offset = zip_listing
      return if count.nil? || count.zero? || count > MAX_ENTRIES
      return if bytes > MAX_LISTING_BYTES || bytes < count * ZIP_ENTRY_BYTES || offset + bytes > @size

      listing = read(offset, bytes)
      names = []
      position = 0
      while position < bytes
        return if names.size == count || listing.byteslice(position, 4) != ZIP_ENTRY || position + ZIP_ENTRY_BYTES > bytes

        name_length, extra_length, comment_length = listing.byteslice(position + 28, 6).unpack("v3")
        names << listing.byteslice(position + ZIP_ENTRY_BYTES, name_length).tr("\\", "/")
        position += ZIP_ENTRY_BYTES + name_length + extra_length + comment_length
      end
      names if names.size == count && position == bytes
    end

    # [entries, bytes, offset] of the listing, as the end of the file gives
    # them; nil when there's no end record.
    def zip_listing
      tail_start = [ @size - ZIP_END_BYTES - MAX_ZIP_COMMENT, 0 ].max
      tail = read(tail_start, ZIP_END_BYTES + MAX_ZIP_COMMENT)
      at = zip_end(tail)
      return if at.nil?

      count, bytes, offset = tail.byteslice(at + 10, 10).unpack("vVV")
      return [ count, bytes, offset ] unless count == 0xFFFF || bytes == 0xFFFFFFFF || offset == 0xFFFFFFFF

      zip64_listing(tail_start + at - ZIP64_LOCATOR_BYTES)
    end

    # Where the end record is: the last whose comment runs exactly to the end
    # of the file. One that doesn't is text inside a comment, perhaps put
    # there to show a listing other programs won't read.
    def zip_end(tail)
      at = tail.rindex(ZIP_END)
      at = at.zero? ? nil : tail.rindex(ZIP_END, at - 1) until at.nil? || ends_file?(tail, at)
      at
    end

    def ends_file?(tail, at)
      comment_length = tail.byteslice(at + 20, 2).to_s.unpack1("v")
      comment_length.present? && at + ZIP_END_BYTES + comment_length == tail.bytesize
    end

    # Some programs write the larger zip format however small the file is.
    def zip64_listing(locator_at)
      return if locator_at.negative?

      locator = read(locator_at, ZIP64_LOCATOR_BYTES)
      return unless locator.start_with?(ZIP64_LOCATOR) && locator.bytesize == ZIP64_LOCATOR_BYTES

      end_at = locator.unpack1("@8Q<")
      return if end_at + ZIP64_END_BYTES > @size

      record = read(end_at, ZIP64_END_BYTES)
      record.unpack("@32Q<Q<Q<") if record.start_with?(ZIP64_END)
    end
  end
end
