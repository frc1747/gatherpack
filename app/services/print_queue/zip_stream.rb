# Writes a zip a piece at a time, so a download of many large files is never
# held in memory or on disk. (rubyzip goes back to fill in each file's size,
# which a download already on its way can't do. Here the sizes follow each
# file instead, as the format allows.)
#
#   PrintQueue::ZipStream.new([ [ "bracket.stl", blob ], ... ]).each { |piece| ... }
#
# A blob is anything whose #download yields the file a piece at a time.
# Names must be unique. The plain zip format ends at 4 GB, so keep the total
# under MAX_BYTES.
require "zlib"

module PrintQueue
  class ZipStream
    include Enumerable

    MAX_BYTES = 3.gigabytes

    LOCAL_HEADER = 0x04034b50
    DATA_DESCRIPTOR = 0x08074b50
    CENTRAL_HEADER = 0x02014b50
    END_OF_LISTING = 0x06054b50
    VERSION = 20
    # Sizes come after the data; names are UTF-8.
    FLAGS = 0x0808
    DEFLATED = 8

    Entry = Struct.new(:name, :offset, :crc, :compressed, :size)

    def initialize(files, at: Time.current)
      @files = files
      @date = [ at.hour << 11 | at.min << 5 | at.sec / 2, (at.year - 1980) << 9 | at.month << 5 | at.day ]
    end

    def each(&block)
      return enum_for(:each) unless block

      @out = block
      @position = 0
      entries = @files.map { |name, blob| write_file(name.to_s.b, blob) }
      write_listing(entries)
    end

    private

    def write(bytes)
      return if bytes.empty?

      @position += bytes.bytesize
      @out.call(bytes)
    end

    def write_file(name, blob)
      entry = Entry.new(name, @position, 0, 0, 0)
      write([ LOCAL_HEADER, VERSION, FLAGS, DEFLATED, *@date, 0, 0, 0, name.bytesize, 0 ].pack("VvvvvvVVVvv") + name)
      start = @position
      deflate = Zlib::Deflate.new(Zlib::DEFAULT_COMPRESSION, -Zlib::MAX_WBITS)
      begin
        blob.download do |piece|
          entry.crc = Zlib.crc32(piece, entry.crc)
          entry.size += piece.bytesize
          write(deflate.deflate(piece))
        end
        write(deflate.finish)
      ensure
        deflate.close
      end
      entry.compressed = @position - start
      write([ DATA_DESCRIPTOR, entry.crc, entry.compressed, entry.size ].pack("VVVV"))
      entry
    end

    def write_listing(entries)
      start = @position
      entries.each do |entry|
        write([ CENTRAL_HEADER, VERSION, VERSION, FLAGS, DEFLATED, *@date, entry.crc, entry.compressed, entry.size,
          entry.name.bytesize, 0, 0, 0, 0, 0, entry.offset ].pack("VvvvvvvVVVvvvvvVV") + entry.name)
      end
      write([ END_OF_LISTING, 0, 0, entries.size, entries.size, @position - start, start, 0 ].pack("VvvvvVVv"))
    end
  end
end
