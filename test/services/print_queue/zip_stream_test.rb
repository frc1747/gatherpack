require "test_helper"
require "open3"

class PrintQueue::ZipStreamTest < ActiveSupport::TestCase
  # Yields its pieces, and counts how many have been asked for.
  Pieces = Struct.new(:pieces, :given) do
    def download
      pieces.each do |piece|
        self.given = given.to_i + 1
        yield piece
      end
    end
  end

  test "what comes out is a zip other programs read" do
    noise = Random.new(1).bytes(200_000)
    files = [ [ "a.stl", Pieces.new([ noise.byteslice(0, 90_000), noise.byteslice(90_000..) ]) ], [ "Müller ß.step", Pieces.new([ "ISO" ]) ], [ "empty.pdf", Pieces.new([]) ] ]
    body = PrintQueue::ZipStream.new(files, at: Time.zone.local(2026, 12, 29, 13, 5, 8)).to_a.join
    Tempfile.create([ "all", ".zip" ], binmode: true) do |file|
      file.write(body)
      file.flush
      Zip::File.open(file.path) do |zip|
        assert_equal [ "a.stl", "Müller ß.step", "empty.pdf" ], zip.entries.map { |entry| entry.name.dup.force_encoding("UTF-8") }
        assert_equal noise, zip.entries.first.get_input_stream.read
        assert_equal [ 2026, 12, 29, 13, 5, 8 ], zip.entries.first.time.then { |at| [ at.year, at.month, at.day, at.hour, at.min, at.sec ] }
      end
      if system("which", "unzip", out: File::NULL, err: File::NULL)
        output, status = Open3.capture2e("unzip", "-t", file.path)
        assert status.success?, output
      end
    end
  end

  test "a file is read only as far as has been sent" do
    second = Pieces.new([ "b" ])
    stream = PrintQueue::ZipStream.new([ [ "a", Pieces.new(Array.new(3) { Random.bytes(100_000) }) ], [ "b", second ] ]).each
    3.times { stream.next }
    assert_nil second.given
  end
end
