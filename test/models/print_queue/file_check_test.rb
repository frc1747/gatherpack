require "test_helper"
require "support/print_queue_world"
require "zip"

class PrintQueue::FileCheckTest < ActiveSupport::TestCase
  Check = PrintQueue::FileCheck

  # Counts what's read, and claims to be as big as it's told.
  class CountingIO < StringIO
    attr_reader :bytes_read
    attr_writer :claimed_size

    def read(length = nil, *)
      raise "read the whole file" if length.nil?

      super.tap { |data| @bytes_read = bytes_read.to_i + data.to_s.bytesize }
    end

    def size
      @claimed_size || super
    end
  end

  def fixture(name)
    file_fixture("print_queue/#{name}")
  end

  def check(bytes, name)
    Check.call(StringIO.new(bytes), name)
  end

  def zip(*names)
    Zip::OutputStream.write_buffer { |out| names.each { |name| out.put_next_entry(name) && out.write("x") } }.string
  end

  # A zip that is nothing but a listing: entries, and an end record saying
  # what it's told to.
  def listing(names, count: names.size, bytes: nil, offset: 0)
    body = names.map { |name| [ "PK\x01\x02", 20, 20, 0, 0, 0, 0, 0, 1, 1, name.bytesize, 0, 0, 0, 0, 0, 0 ].pack("a4v6V3v5V2") + name }.join
    body + [ "PK\x05\x06", 0, 0, count & 0xFFFF, count & 0xFFFF, bytes || body.bytesize, offset, 0 ].pack("a4v4V2v")
  end

  test "each allowed type" do
    { "cube-binary.stl" => :model, "cube-text.stl" => :model, "cube.3mf" => :model, "block.step" => :model,
      "drawing.png" => :extra, "drawing.pdf" => :extra }.each do |name, kind|
      assert_equal kind, Check.call(fixture(name), name), name
      File.open(fixture(name), "rb") { |file| assert_equal kind, Check.call(file, name.upcase), name }
    end
    assert_equal :model, check(fixture("block.step").binread, "block.stp")
    assert_equal :extra, check("\xFF\xD8\xFF\xE0".b + "\0" * 20, "photo.jpg")
    assert_equal :extra, check("RIFF\x24\0\0\0WEBPVP8 ".b + "\0" * 20, "photo.webp")
  end

  test "a binary STL that starts with solid" do
    assert fixture("cube-binary.stl").binread.start_with?("solid")
    assert_equal :model, Check.call(fixture("cube-binary.stl"), "cube.stl")
  end

  test "a file can be read again after the check" do
    io = StringIO.new(fixture("cube.3mf").binread)
    Check.call(io, "cube.3mf")
    assert_equal 0, io.pos
  end

  test "sliced files and CAD files are refused with what to do" do
    %w[part.gcode part.BGCODE plate.gcode.3mf part.gco].each { |name| assert_equal Check::SLICED_MESSAGE, check("G28", name), name }
    assert_equal Check::SLICED_MESSAGE, Check.call(fixture("sliced.3mf"), "plate.3mf")
    %w[part.sldprt part.f3d part.ipt PART.CATPart].each { |name| assert_equal Check::CAD_MESSAGE, check("x", name), name }
    [ "page.html", "part.svg", "part", "part.zip", "", nil ].each { |name| assert_equal Check::TYPES_MESSAGE, check("x", name), name.inspect }
  end

  test "a renamed file of another type is refused" do
    contents = %w[cube-text.stl cube.3mf block.step drawing.png drawing.pdf not-a-model.zip].index_with { |name| fixture(name).binread }
    allowed = { "a.stl" => "cube-text.stl", "a.3mf" => "cube.3mf", "a.step" => "block.step", "a.png" => "drawing.png", "a.pdf" => "drawing.pdf" }
    allowed.each do |name, own|
      contents.except(own).each { |other, bytes| assert_match(/doesn't look like/, check(bytes, name), "#{other} as #{name}") }
    end
    assert_match(/doesn't look like a PNG/, check("<svg onload=alert(1)>", "a.png"))
    assert_match(/doesn't look like an STL/, check("solid gold watch, cheap", "a.stl"))
  end

  test "cut off or miscounted STL files are refused" do
    binary = fixture("cube-binary.stl").binread
    assert_kind_of String, check(binary[0..-2], "a.stl")
    assert_kind_of String, check(binary + "\0", "a.stl")
    assert_kind_of String, check(binary[0, 84], "a.stl")
    assert_kind_of String, check(fixture("cube-text.stl").read.sub(/endsolid.*/m, ""), "a.stl")
  end

  test "empty and too large" do
    assert_equal Check::EMPTY_MESSAGE, check("", "a.stl")
    big = CountingIO.new("ISO-10303-21;")
    big.claimed_size = 50.megabytes + 1
    assert_equal Check::TOO_BIG_MESSAGE, Check.call(big, "a.step")
    assert_nil big.bytes_read
    big.claimed_size = 50.megabytes
    assert_equal :model, Check.call(big, "a.step")
  end

  test "3MF listings: a model part anywhere under 3D, never G-code" do
    assert_equal :model, check(zip("[Content_Types].xml", "3D/Objects/object_1.model"), "a.3mf")
    assert_equal :model, check(listing([ "/3D/3dmodel.model" ]), "a.3mf")
    assert_equal :model, check(listing([ "3D\\3dmodel.model" ]), "a.3mf")
    assert_kind_of String, check(zip("model.model"), "a.3mf")
    [ "Metadata/plate_1.gcode", "Metadata/plate_1.GCODE.md5", "x.bgcode" ].each do |name|
      assert_equal Check::SLICED_MESSAGE, check(listing([ "3D/3dmodel.model", name ]), "a.3mf"), name
    end
  end

  test "the larger zip format is read too" do
    names = listing([ "3D/3dmodel.model" ])
    body = names[0...-22]
    record = [ "PK\x06\x06", 44, 45, 45, 0, 0, 1, 1, body.bytesize, 0 ].pack("a4Q<v2V2Q<4")
    locator = [ "PK\x06\x07", 0, body.bytesize, 1 ].pack("a4VQ<V")
    ending = [ "PK\x05\x06", 0, 0, 0xFFFF, 0xFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0 ].pack("a4v4V2v")

    assert_equal :model, check(body + record + locator + ending, "a.3mf")
    assert_kind_of String, check(body + ending, "a.3mf")
    far = [ "PK\x06\x07", 0, 2**63, 1 ].pack("a4VQ<V")
    assert_kind_of String, check(body + record + far + ending, "a.3mf")
  end

  test "an end record hidden in a comment is passed over" do
    real = ->(comment) { zip = listing([ "3D/3dmodel.model", "Metadata/plate_1.gcode" ]); zip[0...-2] + [ comment.bytesize ].pack("v") + comment }
    decoy = listing([ "3D/3dmodel.model" ]).last(22)

    assert_equal Check::SLICED_MESSAGE, check(real.("#{decoy}!"), "a.3mf"), "a byte too many after it"
    assert_equal Check::SLICED_MESSAGE, check(real.("PK\x05\x06"), "a.3mf"), "cut short"
    assert_equal Check::SLICED_MESSAGE, check(real.("#{decoy}!" * 50), "a.3mf"), "many of them"
    harmless = listing([ "3D/3dmodel.model" ])
    assert_equal :model, check(harmless[0...-2] + [ 10 ].pack("v") + "PK\x05\x06 notes", "a.3mf")
    assert_match(/doesn't look like a 3MF/, check(harmless + "!", "a.3mf"))
    assert_match(/doesn't look like a 3MF/, check("PK\x05\x06".b * 16_000, "a.3mf"))
  end

  test "a listing that lies about its counts or sizes is refused" do
    names = [ "3D/3dmodel.model", "other" ]
    [ { count: 1 }, { count: 3 }, { count: 0 }, { count: 60_000 }, { bytes: 10 }, { bytes: 900_000 }, { bytes: 0xFFFFFFF0 }, { offset: 5 }, { offset: 0xFFFFFFF0 } ].each do |lie|
      assert_match(/doesn't look like a 3MF/, check(listing(names, **lie), "a.3mf"), lie.inspect)
    end
    [ "PK\x05\x06", "PK\x05\x06#{"\0" * 18}", "PK\x05\x06" * 20_000, "PK\x01\x02" * 1_000 ].each do |junk|
      assert_kind_of String, check(junk.b, "a.3mf")
    end
  end

  test "a huge listing costs almost nothing" do
    io = CountingIO.new(listing([ "3D/3dmodel.model" ] + Array.new(60_000) { |n| "#{n}/#{"x" * 60}" }))
    assert_operator io.size, :>, 5.megabytes
    before = GC.stat(:total_allocated_objects)

    assert_match(/doesn't look like a 3MF/, Check.call(io, "a.3mf"))
    assert_operator io.bytes_read, :<, 100.kilobytes
    assert_operator GC.stat(:total_allocated_objects) - before, :<, 5_000
  end

  test "no type is read whole" do
    { "a.stl" => "solid x\n facet normal 0 0 1\n", "a.step" => "ISO-10303-21;", "a.3mf" => "PK", "a.png" => "\x89PNG\r\n\x1A\n" }.each do |name, start|
      io = CountingIO.new(start.b + " " * 5.megabytes)
      Check.call(io, name)
      assert_operator io.bytes_read, :<, 100.kilobytes, name
    end
  end
end
