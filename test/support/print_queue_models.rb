require "zip"

# Builds model files for 3D print queue tests, in memory.
module PrintQueueModels
  CORE = "http://schemas.microsoft.com/3dmanufacturing/core/2015/02".freeze
  PRODUCTION = "http://schemas.microsoft.com/3dmanufacturing/production/2015/06".freeze
  MODEL_RELATIONSHIP = "http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel".freeze

  # The eight corners of a box, from a point.
  def box_corners(width, depth, height, from: [ 0, 0, 0 ])
    [ 0, width ].product([ 0, depth ], [ 0, height ]).map { |corner| corner.zip(from).map(&:sum) }
  end

  # Triangles through all of a box's corners, enough to measure it by.
  def binary_stl(width, depth, height, header: "", **options)
    corners = box_corners(width, depth, height, **options)
    triangles = [ corners[0, 3], corners[3, 3], corners[5, 3] ]
    header.ljust(80).b + [ triangles.size ].pack("V") + triangles.map { |points| [ 0, 0, 0, *points.flatten ].pack("e12") + "\0\0" }.join
  end

  def text_stl(points)
    facets = points.each_slice(3).map do |corners|
      "facet normal 0 0 0\nouter loop\n#{corners.map { |corner| "vertex #{corner.join(" ")}\n" }.join}endloop\nendfacet\n"
    end
    "solid part\n#{facets.join}endsolid part\n"
  end

  def mesh_object(id, width, depth, height, **options)
    vertices = box_corners(width, depth, height, **options).map { |x, y, z| %(<vertex x="#{x}" y="#{y}" z="#{z}"/>) }.join
    %(<object id="#{id}" type="model"><mesh><vertices>#{vertices}</vertices><triangles><triangle v1="0" v2="1" v3="2"/></triangles></mesh></object>)
  end

  # A box with all its sides, to look at. attributes: more for the object.
  def solid_box(id, width, depth, height, attributes: "")
    sides = [ [ 0, 1, 3, 2 ], [ 4, 6, 7, 5 ], [ 0, 4, 5, 1 ], [ 2, 3, 7, 6 ], [ 0, 2, 6, 4 ], [ 1, 5, 7, 3 ] ]
    triangles = sides.flat_map { |a, b, c, d| [ [ a, b, c ], [ a, c, d ] ] }.map { |a, b, c| %(<triangle v1="#{a}" v2="#{b}" v3="#{c}"/>) }.join
    mesh_object(id, width, depth, height).sub("<object ", "<object #{attributes} ").sub(%r{<triangles>.*</triangles>}, "<triangles>#{triangles}</triangles>")
  end

  # components: [ [ object id, transform or nil ], ... ]
  def components_object(id, components)
    inside = components.map { |object, transform| %(<component objectid="#{object}"#{%( transform="#{transform}") if transform}/>) }.join
    %(<object id="#{id}" type="model"><components>#{inside}</components></object>)
  end

  def model_xml(objects, items, unit: "millimeter", prolog: "")
    build = items.map { |object, transform| %(<item objectid="#{object}"#{%( transform="#{transform}") if transform}/>) }.join
    %(<?xml version="1.0" encoding="UTF-8"?>#{prolog}<model unit="#{unit}" xmlns="#{CORE}" xmlns:p="#{PRODUCTION}">) +
      "<resources>#{Array(objects).join}</resources><build>#{build}</build></model>"
  end

  # A 3MF holding a model, and others by name.
  def three_mf(model, root: "3D/3dmodel.model", **others)
    rels = %(<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">) +
      %(<Relationship Id="rel0" Target="/#{root}" Type="#{MODEL_RELATIONSHIP}"/></Relationships>)
    Zip::OutputStream.write_buffer do |zip|
      { "_rels/.rels" => rels, root => model, **others.transform_keys(&:to_s) }.each do |name, content|
        zip.put_next_entry(name)
        zip.write(content)
      end
    end.string
  end

  # A zip whose files say they're empty, and all are the same bytes, there
  # once. compression: 0 for as they are, 8 when content is deflated already.
  def lying_zip(names, content, compression: 0)
    header = ->(name) { [ 20, 0, compression, 0, 33, Zlib.crc32(content), content.bytesize, 0, name.bytesize, 0 ].pack("v5V3v2") }
    local = [ 0x04034b50 ].pack("V") + header.call(names.first) + names.first + content
    listing = names.map { |name| [ 0x02014b50, 20 ].pack("Vv") + header.call(name) + [ 0, 0, 0, 0, 0 ].pack("v3V2") + name }.join
    (local.b + listing.b + [ 0x06054b50, 0, 0, names.size, names.size, listing.bytesize, local.bytesize, 0 ].pack("Vv4V2v"))
  end

  # A zip of one file with its sizes and places in the large (zip64) form, as
  # some programs write small ones too.
  def large_form_zip(name, content)
    packed = Zlib::Deflate.new(nil, -Zlib::MAX_WBITS).deflate(content, Zlib::FINISH)
    header = [ 45, 0, 8, 0, 33, Zlib.crc32(content), 0xffffffff, 0xffffffff, name.bytesize ].pack("v5V3v")
    sizes = [ content.bytesize, packed.bytesize ]
    local = [ 0x04034b50 ].pack("V") + header + [ 20 ].pack("v") + name.b + [ 1, 16, *sizes ].pack("v2Q<2") + packed
    listing = [ 0x02014b50, 45 ].pack("Vv") + header + [ 28, 0, 0, 0, 0, 0xffffffff ].pack("v4V2") + name.b + [ 1, 24, *sizes, 0 ].pack("v2Q<3")
    large_end = [ 0x06064b50, 44, 45, 45, 0, 0, 1, 1, listing.bytesize, local.bytesize ].pack("VQ<v2V2Q<4")
    locator = [ 0x07064b50, 0, local.bytesize + listing.bytesize, 1 ].pack("VVQ<V")
    local + listing + large_end + locator + [ 0x06054b50, 0, 0, 0xffff, 0xffff, 0xffffffff, 0xffffffff, 0 ].pack("Vv4V2v")
  end

  # Deflated bytes that come out as this many times 258 of the letter a, all
  # in one block, so there's no pause to stop at.
  def endless_deflate(repeats)
    [ "110" + "10010001" + "1100010100000" * repeats + "0000000" ].pack("b*")
  end

  # A form upload of these bytes.
  def model_upload(bytes, name)
    file = Tempfile.new([ "model", File.extname(name) ], binmode: true)
    file.write(bytes)
    file.rewind
    Rack::Test::UploadedFile.new(file, "application/octet-stream", true, original_filename: name)
  end
end
