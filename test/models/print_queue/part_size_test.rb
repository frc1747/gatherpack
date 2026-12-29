require "test_helper"
require "support/print_queue_models"

class PrintQueue::PartSizeTest < ActiveSupport::TestCase
  include PrintQueueModels

  # A quarter turn about Z, then moved.
  QUARTER_TURN = "0 1 0 -1 0 0 0 0 1 100 0 0".freeze

  test "the fixtures' cubes" do
    %w[cube-binary.stl cube-text.stl cube.3mf].each do |name|
      assert_equal [ 20.0, 20.0, 20.0 ], PrintQueue::PartSize.read(file_fixture("print_queue/#{name}"), name), name
    end
  end

  # -- STL ---------------------------------------------------------------------

  test "a binary STL, wherever its corners are" do
    assert_equal [ 142.0, 88.0, 30.5 ], read(binary_stl(142, 88, 30.5, from: [ -71, 10, -400 ]), "a.stl")
  end

  test "a binary STL whose header says solid" do
    assert_equal [ 3.0, 4.0, 5.0 ], read(binary_stl(3, 4, 5, header: "solid part"), "a.STL")
  end

  test "a binary STL longer than one read" do
    small, large = binary_stl(1, 1, 1), binary_stl(9, 8, 7)
    bytes = "".ljust(80) + [ 6003 ].pack("V") + small.byteslice(84..) * 2000 + large.byteslice(84..)
    assert_equal [ 9.0, 8.0, 7.0 ], read(bytes, "a.stl")
  end

  test "a text STL, with exponents and any case" do
    assert_equal [ 10.0, 20.0, 5.0 ], read(text_stl([ %w[-5 0 0], %w[5.0E0 2e+1 0], %w[0 0 5] ]), "a.stl")
    assert_equal [ 10.0, 20.0, 5.0 ], read(text_stl([ %w[-5 0 0], %w[5 20 0], %w[0 0 5] ]).upcase, "a.stl")
  end

  test "an STL that can't be measured" do
    assert_nil read(text_stl([ %w[0 0 0], %w[1 nan 0], %w[0 1 1] ]), "a.stl"), "not a number"
    assert_nil read(text_stl([ [ 0, 0, 0 ], [ "1" * 5000, 1, 1 ], [ 0, 1, 1 ] ]), "a.stl"), "a line too long"
    assert_nil read(text_stl([ [ 0, 0, 0 ] ] * 3), "a.stl"), "a single point"
    assert_nil read(binary_stl(Float::INFINITY, 1, 1), "a.stl"), "endless"
    assert_nil read(binary_stl(2_000_000, 1, 1), "a.stl"), "more than the columns hold"
    assert_nil read("".ljust(80) + [ 0 ].pack("V"), "a.stl"), "no triangles"
  end

  # -- 3MF ---------------------------------------------------------------------

  test "a 3MF in each unit" do
    { "micron" => 0.02, "millimeter" => 20.0, "centimeter" => 200.0, "inch" => 508.0, "foot" => 6096.0, "meter" => 20_000.0 }.each do |unit, side|
      assert_equal [ side ] * 3, read(three_mf(model_xml(mesh_object(1, 20, 20, 20), [ [ 1 ] ], unit: unit)), "a.3mf"), unit
    end
    assert_nil read(three_mf(model_xml(mesh_object(1, 20, 20, 20), [ [ 1 ] ], unit: "cubit")), "a.3mf")
  end

  test "a 3MF's items are turned and moved" do
    assert_equal [ 20.0, 10.0, 30.0 ], read(three_mf(model_xml(mesh_object(1, 10, 20, 30), [ [ 1, QUARTER_TURN ] ])), "a.3mf")
    # The two items together: 0 to 10, and 80 to 100.
    assert_equal [ 100.0, 20.0, 30.0 ], read(three_mf(model_xml(mesh_object(1, 10, 20, 30), [ [ 1 ], [ 1, QUARTER_TURN ] ])), "a.3mf")
  end

  test "a cube on its corner is measured by its corners, not its box" do
    turn = Math.sqrt(0.5)
    size = read(three_mf(model_xml([ mesh_object(1, 10, 10, 10) ], [ [ 1, "#{turn} #{turn} 0 #{-turn} #{turn} 0 0 0 1 0 0 0" ] ])), "a.3mf")
    assert_equal [ 14.14, 14.14, 10.0 ], size

    # Turned twice, it's square again.
    twice = [ mesh_object(1, 10, 10, 10), components_object(2, [ [ 1, "#{turn} #{turn} 0 #{-turn} #{turn} 0 0 0 1 0 0 0" ] ]) ]
    assert_equal [ 10.0, 10.0, 10.0 ], read(three_mf(model_xml(twice, [ [ 2, "#{turn} #{turn} 0 #{-turn} #{turn} 0 0 0 1 0 0 0" ] ])), "a.3mf")
  end

  test "components are placed first, then their object" do
    objects = [ mesh_object(1, 10, 20, 30), components_object(2, [ [ 1 ], [ 1, "1 0 0 0 1 0 0 0 1 40 0 0" ] ]) ]
    assert_equal [ 50.0, 20.0, 30.0 ], read(three_mf(model_xml(objects, [ [ 2 ] ])), "a.3mf")
    # The move is turned with them, and doubled in height.
    assert_equal [ 20.0, 50.0, 60.0 ], read(three_mf(model_xml(objects, [ [ 2, "0 1 0 -1 0 0 0 0 2 0 0 0" ] ])), "a.3mf")
  end

  test "an object nothing places isn't measured" do
    objects = [ mesh_object(1, 10, 20, 30), mesh_object(2, 500, 500, 500) ]
    assert_equal [ 10.0, 20.0, 30.0 ], read(three_mf(model_xml(objects, [ [ 1 ] ])), "a.3mf")
  end

  test "an extension's own vertices aren't corners" do
    slices = %(<s:slicestack xmlns:s="http://schemas.microsoft.com/3dmanufacturing/slice/2015/07" id="9">) +
      %(<s:slice ztop="1"><s:vertices><s:vertex x="900" y="900"/></s:vertices></s:slice></s:slicestack>)
    box = mesh_object(1, 10, 20, 30)
    { "after" => [ box, slices ], "before" => [ slices, box ], "inside" => [ box.sub("</mesh>", "#{slices}</mesh>") ],
      "a core one after" => [ box, %(<vertices><vertex x="900" y="900" z="900"/></vertices>) ] }.each do |where, resources|
      assert_equal [ 10.0, 20.0, 30.0 ], read(three_mf(model_xml(resources, [ [ 1 ] ])), "a.3mf"), where
    end
  end

  test "objects in other models of the file" do
    root = model_xml(%(<object id="5"><components><component p:path="/3D/Objects/one.model" objectid="1"/></components></object>), [ [ 5 ] ])
    others = { "3D/Objects/one.model" => model_xml(mesh_object(1, 7, 8, 9), []) }
    assert_equal [ 7.0, 8.0, 9.0 ], read(three_mf(root, **others), "a.3mf")
    assert_equal [ 7.0, 8.0, 9.0 ], read(three_mf(root, root: "3D/other.model", **others), "a.3mf")
    assert_nil read(three_mf(root), "a.3mf"), "one that isn't there"
  end

  test "a 3MF that can't be measured" do
    assert_nil read(three_mf(model_xml(mesh_object(1, 1, 1, 1), [])), "a.3mf"), "nothing placed"
    assert_nil read(three_mf(model_xml(mesh_object(1, 1, 1, 1), [ [ 9 ] ])), "a.3mf"), "no such object"
    assert_nil read(three_mf(model_xml(mesh_object(1, 1, 1, 1), [ [ 1, "1 0 0" ] ])), "a.3mf"), "half a transform"
    assert_nil read(three_mf(model_xml(mesh_object(1, 1, 1, 1).sub('x="0"', 'x="wide"'), [ [ 1 ] ])), "a.3mf"), "not a number"
    assert_nil read(three_mf(model_xml(mesh_object(1, 1, 1, 1).sub('x="0"', ""), [ [ 1 ] ])), "a.3mf"), "half a corner"
    assert_nil read(three_mf(model_xml(mesh_object(1, 1, 1, 1), [ [ 1 ] ]).byteslice(0, 300)), "a.3mf"), "cut off"
    assert_nil read(three_mf("not xml"), "a.3mf")
    assert_nil read("PK not a zip", "a.3mf")
  end

  # -- Hostile files -----------------------------------------------------------

  test "a zip bomb stops at the bytes allowed, whatever sizes it claims" do
    bomb = three_mf(model_xml(mesh_object(1, 1, 1, 1), [ [ 1 ] ], prolog: "<!--#{"a" * 1000}-->" * 8000))
    assert_operator bomb.bytesize, :<, 100.kilobytes
    assert_nil read(bomb, "a.3mf", bytes: 1.megabyte)
    read_so_far = unpacked_while { read(bomb, "a.3mf", bytes: 1.megabyte) }
    assert_operator read_so_far, :<, 2.megabytes

    # The same, saying it's ten bytes long.
    size = [ model_xml(mesh_object(1, 1, 1, 1), [ [ 1 ] ], prolog: "<!--#{"a" * 1000}-->" * 8000).bytesize ].pack("V")
    lying = bomb.b.gsub(size, [ 10 ].pack("V"))
    assert_not_equal bomb.b, lying
    read_so_far = unpacked_while { assert_nil read(lying, "a.3mf", bytes: 1.megabyte) }
    assert_operator read_so_far, :<, 2.megabytes
  end

  test "one endless comment, tag or text stops early" do
    plain = model_xml(mesh_object(1, 1, 1, 1), [ [ 1 ] ])
    long = "a" * 40.megabytes
    { "comment" => plain.sub("<model", "<!--#{long}--><model"), "tag" => plain.sub("<build", %(<build z="#{long}")), "text" => plain.sub("<build>", "<build>#{long}") }.each do |what, xml|
      bytes = three_mf(xml)
      read_so_far = unpacked_while { assert_nil read(bytes, "a.3mf"), what }
      assert_operator read_so_far, :<, 2.megabytes, what
    end
  end

  test "no document type, so no entities" do
    laughs = (1..9).map { |n| %(<!ENTITY a#{n} "#{"&a#{n - 1};" * 10}">) }.join
    prolog = %(<!DOCTYPE model [<!ENTITY a0 "ha">#{laughs}]>)
    assert_nil read(three_mf(model_xml(mesh_object("&a9;", 1, 1, 1), [ [ "&a9;" ] ], prolog: prolog)), "a.3mf")
    # Even one that does no harm.
    assert_nil read(three_mf(model_xml(mesh_object(1, 1, 1, 1), [ [ 1 ] ], prolog: "<!DOCTYPE model>")), "a.3mf")
    outside = %(<!DOCTYPE model SYSTEM "file:///etc/hostname">)
    assert_nil read(three_mf(model_xml(mesh_object(1, 1, 1, 1), [ [ 1 ] ], prolog: outside)), "a.3mf")
  end

  test "components too deep, in a circle, or doubling at each level" do
    chain = ->(length, times) do
      objects = [ mesh_object(1, 1, 1, 1) ] + (2..length).map { |id| components_object(id, [ [ id - 1 ] ] * times) }
      three_mf(model_xml(objects, [ [ length ] ]))
    end
    assert_equal [ 1.0, 1.0, 1.0 ], read(chain.call(16, 1), "a.3mf")
    assert_nil read(chain.call(17, 1), "a.3mf")
    circle = [ components_object(1, [ [ 2 ] ]), components_object(2, [ [ 1 ] ]) ]
    assert_nil read(three_mf(model_xml(circle, [ [ 1 ] ])), "a.3mf")
    # 10 ** 14 copies.
    assert_quick { assert_nil read(chain.call(15, 10), "a.3mf") }
  end

  test "no more objects, components and items are kept than may be placed" do
    mesh = mesh_object(1, 1, 1, 1)
    move = "1 0 0 0 1 0 0 0 1 0 0 0"
    { "objects" => model_xml([ mesh, %(<object id="2"/>) * 200_000 ], [ [ 1 ] ]),
      "components" => model_xml([ mesh, components_object(2, [ [ 1, move ] ] * 200_000) ], [ [ 1 ] ]),
      "items" => model_xml(mesh, [ [ 1, move ] ] * 200_000) }.each do |what, xml|
      bytes = three_mf(xml)
      read_so_far = unpacked_while { assert_nil read(bytes, "a.3mf"), what }
      assert_operator read_so_far, :<, xml.bytesize / 2, "stops while reading #{what}"
    end
    # Two objects, a component and an item.
    small = three_mf(model_xml([ mesh, components_object(2, [ [ 1 ] ]) ], [ [ 2 ] ]))
    assert_nil read(small, "a.3mf", placements: 3)
    assert_equal [ 1.0, 1.0, 1.0 ], read(small, "a.3mf", placements: 4)
  end

  test "no long names are kept" do
    long = "9" * 2.kilobytes
    assert_nil read(three_mf(model_xml(mesh_object(long, 1, 1, 1), [ [ long ] ])), "a.3mf")
    assert_nil read(three_mf(model_xml(mesh_object(1, 1, 1, 1), [ [ 1 ] ], unit: long)), "a.3mf")
    assert_nil read(three_mf(model_xml(mesh_object(1, 1, 1, 1), [ [ 1 ] ]).sub("<item ", %(<item p:path="#{long}" ))), "a.3mf")
  end

  test "stops at the elements and the time allowed" do
    assert_nil read(three_mf(model_xml(mesh_object(1, 1, 1, 1), [ [ 1 ] ])), "a.3mf", elements: 10)
    assert_nil read(binary_stl(1, 1, 1), "a.stl", elements: 2)
    assert_nil read(text_stl(box_corners(1, 1, 1).first(6)), "a.stl", elements: 5)
    assert_nil read(three_mf(model_xml(mesh_object(1, 1, 1, 1), [ [ 1 ] ])), "a.3mf", seconds: -1)
  end

  test "other files aren't read" do
    assert_nil PrintQueue::PartSize.read(file_fixture("print_queue/block.step"), "block.step")
    assert_nil PrintQueue::PartSize.read(file_fixture("print_queue/sliced.3mf"), "sliced.3mf")
    assert_nil PrintQueue::PartSize.read(file_fixture("print_queue/drawing.png"), "drawing.stl")
  end

  private

  def read(bytes, name, **limits)
    Tempfile.create("model", binmode: true) do |file|
      file.write(bytes)
      file.flush
      PrintQueue::PartSize.read(file.path, name, **limits)
    end
  end

  # How many bytes the XML reader was given while the block ran.
  def unpacked_while
    total = 0
    input = PrintQueue::PartSize::ThreeMf::CountedInput
    original = input.instance_method(:read)
    input.define_method(:read) { |length| original.bind_call(self, length).tap { |piece| total += piece.to_s.bytesize } }
    yield
    total
  ensure
    input.define_method(:read, original)
  end

  def assert_quick(&block)
    Timeout.timeout(10, &block)
  end
end
