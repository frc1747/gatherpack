# Sample data for feature/print-queue.
#
# The 3D Print Team sits directly under Northwind Community: Tara manages
# it, Liam (liam@example.com) and Vic are adults on it and Wes is from Youth
# Program. Anyone in Northwind can ask; parents who aren't members can't.
# Printers: the group's in Community Hall, and Liam's, Wes's and Tara's own
# (Tara's isn't taking prints).
#
# Ella is member@example.com, so most of what needs a requester is hers:
#
# - Shelf pegs: a draft (Ella).
# - Garden bed brackets: marked Do first, nobody has taken it. The rail is
#   longer than every printer but the group's.
# - Walker cup holder: a link instead of a file, and not sure of anything.
# - Tent pole clips: 20 copies shared by Liam (printing 12) and Wes (5);
#   3 are still to take. Uma follows it.
# - Sign holder: Quinn added version 2 after Liam started on version 1.
# - Drawer pulls: 4 of 6 came out; Wes is printing the other 2 again.
# - Game pieces: Liam is five days past the date he gave.
# - Key tags: ready on the Print shelf for Ella.
# - Phone stand: sent back to Ella with a comment.
# - Chair feet: one of four cracked, so it's back in the queue (Ella).
# - Coat hook: doesn't fit; Isla is fixing the design.
# - Cable clips and Spool holder: done, one handed over and one picked up.
# - Trophy: declined. Bookends: cancelled after Vic took them.
#
# Every step goes through PrintQueue::Actions at the time it says it
# happened, so timelines read as real use does. The feature is off while
# they're made: that sends no notices.
module Hbr
  module SampleData
    # Small real models: a flat outline ([x, y] corners, counterclockwise)
    # raised to a height, as STL, 3MF or STEP, and a drawing of it as PNG.
    module PrintModels
      module_function

      def round(diameter, sides = 24)
        Array.new(sides) do |i|
          angle = 2 * Math::PI * i / sides
          [ (diameter / 2.0 * (1 + Math.cos(angle))).round(4), (diameter / 2.0 * (1 + Math.sin(angle))).round(4) ]
        end
      end

      def stl(outline, height)
        points, triangles = mesh(outline, height)
        facets = triangles.map do |triangle|
          a, b, c = triangle.map { |i| points[i] }
          (normal(a, b, c) + a + b + c).pack("e12") + [ 0 ].pack("v")
        end
        "Northwind sample part".ljust(80).b + [ triangles.size ].pack("V") + facets.join
      end

      def threemf(outline, height)
        points, triangles = mesh(outline, height)
        vertices = points.map { |x, y, z| %(<vertex x="#{x}" y="#{y}" z="#{z}"/>) }
        faces = triangles.map { |a, b, c| %(<triangle v1="#{a}" v2="#{b}" v3="#{c}"/>) }
        xml = %(<?xml version="1.0" encoding="UTF-8"?>\n)
        files = {
          "[Content_Types].xml" => %(#{xml}<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">) +
            %(<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>) +
            %(<Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/></Types>),
          "_rels/.rels" => %(#{xml}<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">) +
            %(<Relationship Id="rel0" Target="/3D/3dmodel.model" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/></Relationships>),
          "3D/3dmodel.model" => %(#{xml}<model unit="millimeter" xml:lang="en-US" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02">) +
            %(<resources><object id="1" type="model"><mesh><vertices>#{vertices.join}</vertices><triangles>#{faces.join}</triangles></mesh></object></resources>) +
            %(<build><item objectid="1"/></build></model>)
        }
        Zip::OutputStream.write_buffer do |zip|
          files.each do |name, body|
            zip.put_next_entry(name)
            zip.write(body)
          end
        end.string
      end

      def step(outline, height)
        rows = []
        add = ->(text) { "##{rows.push(text).size}" }
        list = ->(values) { "(#{values.join(",")})" }
        point = ->(at) { add.call("CARTESIAN_POINT('',#{list.call(at.map(&:to_f))})") }
        direction = ->(at) { add.call("DIRECTION('',#{list.call(at.map(&:to_f))})") }
        axes = ->(at, up, side) { add.call("AXIS2_PLACEMENT_3D('',#{point.call(at)},#{direction.call(up)},#{direction.call(side)})") }
        corner = ->(at) { [ at, add.call("VERTEX_POINT('',#{point.call(at)})") ] }
        edge = lambda do |(from, first), (to, last)|
          along = to.zip(from).map { |a, b| a - b }
          length = Math.sqrt(along.sum { |v| v * v })
          vector = add.call("VECTOR('',#{direction.call(along.map { |v| v / length })},1.0)")
          add.call("EDGE_CURVE('',#{first},#{last},#{add.call("LINE('',#{point.call(from)},#{vector})")},.T.)")
        end
        face = lambda do |edges, at, up, side|
          turns = edges.map { |curve, forward| add.call("ORIENTED_EDGE('',*,*,#{curve},#{forward ? ".T." : ".F."})") }
          bound = add.call("FACE_OUTER_BOUND('',#{add.call("EDGE_LOOP('',#{list.call(turns)})")},.T.)")
          add.call("ADVANCED_FACE('',(#{bound}),#{add.call("PLANE('',#{axes.call(at, up, side)})")},.T.)")
        end

        count = outline.size
        low = outline.map { |x, y| corner.call([ x, y, 0 ]) }
        high = outline.map { |x, y| corner.call([ x, y, height ]) }
        following = ->(i) { (i + 1) % count }
        below = Array.new(count) { |i| edge.call(low[i], low[following.call(i)]) }
        above = Array.new(count) { |i| edge.call(high[i], high[following.call(i)]) }
        upright = Array.new(count) { |i| edge.call(low[i], high[i]) }
        faces = Array.new(count) do |i|
          j = following.call(i)
          run, rise = outline[j][0] - outline[i][0], outline[j][1] - outline[i][1]
          length = Math.hypot(run, rise)
          face.call([ [ below[i], true ], [ upright[j], true ], [ above[i], false ], [ upright[i], false ] ],
            low[i].first, [ rise / length, -run / length, 0 ], [ 0, 0, 1 ])
        end
        faces << face.call(above.map { |curve| [ curve, true ] }, [ 0, 0, height ], [ 0, 0, 1 ], [ 1, 0, 0 ])
        faces << face.call(below.reverse.map { |curve| [ curve, false ] }, [ 0, 0, 0 ], [ 0, 0, -1 ], [ 1, 0, 0 ])
        solid = add.call("MANIFOLD_SOLID_BREP('Part',#{add.call("CLOSED_SHELL('',#{list.call(faces)})")})")

        mm = add.call("(LENGTH_UNIT()NAMED_UNIT(*)SI_UNIT(.MILLI.,.METRE.))")
        radian = add.call("(NAMED_UNIT(*)PLANE_ANGLE_UNIT()SI_UNIT($,.RADIAN.))")
        steradian = add.call("(NAMED_UNIT(*)SI_UNIT($,.STERADIAN.)SOLID_ANGLE_UNIT())")
        accuracy = add.call("UNCERTAINTY_MEASURE_WITH_UNIT(LENGTH_MEASURE(1.E-05),#{mm},'distance_accuracy_value','')")
        space = add.call("(GEOMETRIC_REPRESENTATION_CONTEXT(3)GLOBAL_UNCERTAINTY_ASSIGNED_CONTEXT((#{accuracy}))" \
          "GLOBAL_UNIT_ASSIGNED_CONTEXT((#{mm},#{radian},#{steradian}))REPRESENTATION_CONTEXT('',''))")
        shape = add.call("ADVANCED_BREP_SHAPE_REPRESENTATION('',(#{axes.call([ 0, 0, 0 ], [ 0, 0, 1 ], [ 1, 0, 0 ])},#{solid}),#{space})")
        application = add.call("APPLICATION_CONTEXT('automotive_design')")
        add.call("APPLICATION_PROTOCOL_DEFINITION('international standard','automotive_design',2000,#{application})")
        product = add.call("PRODUCT('Part','Part','',(#{add.call("PRODUCT_CONTEXT('',#{application},'mechanical')")}))")
        formation = add.call("PRODUCT_DEFINITION_FORMATION('','',#{product})")
        definition = add.call("PRODUCT_DEFINITION('design','',#{formation},#{add.call("PRODUCT_DEFINITION_CONTEXT('part definition',#{application},'design')")})")
        add.call("SHAPE_DEFINITION_REPRESENTATION(#{add.call("PRODUCT_DEFINITION_SHAPE('','',#{definition})")},#{shape})")

        <<~STEP
          ISO-10303-21;
          HEADER;
          FILE_DESCRIPTION(('Northwind sample part'),'2;1');
          FILE_NAME('part.step','2026-01-01T00:00:00',(''),(''),'','','');
          FILE_SCHEMA(('AUTOMOTIVE_DESIGN { 1 0 10303 214 1 1 1 1 }'));
          ENDSEC;
          DATA;
          #{rows.each_with_index.map { |text, i| "##{i + 1}=#{text};" }.join("\n")}
          ENDSEC;
          END-ISO-10303-21;
        STEP
      end

      # The outline seen from above, blue on white, 4 dots to the millimeter.
      def png(outline)
        width, height = outline.transpose.map { |values| (values.max * 4).ceil + 40 }
        lines = Array.new(height) do |row|
          dots = Array.new(width) { |column| inside?(outline, (column - 19.5) / 4, (height - row - 20.5) / 4) ? [ 28, 113, 216 ] : [ 255, 255, 255 ] }
          "\0".b + dots.flatten.pack("C*")
        end
        chunk = ->(type, body) { [ body.bytesize ].pack("N") + type.b + body + [ Zlib.crc32(type.b + body) ].pack("N") }
        "\x89PNG\r\n\x1A\n".b + chunk.call("IHDR", [ width, height, 8, 2, 0, 0, 0 ].pack("NNC5")) +
          chunk.call("IDAT", Zlib::Deflate.deflate(lines.join)) + chunk.call("IEND", "".b)
      end

      # [points, triangles as indexes into them], facing outward.
      def mesh(outline, height)
        count = outline.size
        points = [ 0, height ].flat_map { |z| outline.map { |x, y| [ x.to_f, y.to_f, z.to_f ] } }
        flat = triangulate(outline)
        sides = Array.new(count) { |i| (i + 1) % count }.each_with_index.flat_map do |j, i|
          [ [ i, j, j + count ], [ i, j + count, i + count ] ]
        end
        [ points, flat.map(&:reverse) + flat.map { |triangle| triangle.map { |i| i + count } } + sides ]
      end

      # Cuts off one corner at a time that holds no other corner.
      def triangulate(outline)
        left = outline.each_index.to_a
        triangles = []
        while left.size > 3
          at = left.each_index.find do |i|
            a, b, c = [ left[i - 1], left[i], left[(i + 1) % left.size] ].map { |index| outline[index] }
            turn(a, b, c).positive? && (left.map { |index| outline[index] } - [ a, b, c ]).none? do |point|
              [ [ a, b ], [ b, c ], [ c, a ] ].all? { |from, to| turn(from, to, point) >= 0 }
            end
          end
          raise Error, "A sample part's outline crosses itself or runs clockwise" if at.nil?

          triangles << [ left[at - 1], left[at], left[(at + 1) % left.size] ]
          left.delete_at(at)
        end
        triangles << left
      end

      def turn(a, b, c)
        (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
      end

      def normal(a, b, c)
        u, v = [ b, c ].map { |point| point.zip(a).map { |to, from| to - from } }
        across = [ u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0] ]
        length = Math.sqrt(across.sum { |value| value * value })
        across.map { |value| value / length }
      end

      def inside?(outline, x, y)
        outline.each_with_index.count { |(ax, ay), i|
          bx, by = outline[i - 1]
          (ay > y) != (by > y) && x < (bx - ax) * (y - ay) / (by - ay).to_f + ax
        }.odd?
      end
    end
  end
end

Hbr::SampleData.feature "feature/print-queue" do |s|
  models = Hbr::SampleData::PrintModels
  actions = PrintQueue::Actions
  root = s.team(:root)

  team = s.team!(:print_team, "3D Print Team", TeamType.find_by!(name: "Crew"), "#813d9c", root)
  tara, vic, wes = %w[Tara Vic Wes].map { |first| s.person(first) }
  liam = s.login!(:print_team, "liam", "Liam", s.person("Liam").last_name)
  s.member!(tara, team, manager: true)
  [ liam, vic, wes ].each { |person| s.member!(person, team) }
  s.setting :prints_team, team.id
  s.setting :prints_requesters, root.id

  # Found or made by name, as someone may have renamed the starting rows.
  PrintQueue::Lists.seed!
  material = ->(name) { PrintMaterial.find_or_create_by!(name: name) }
  color = ->(name) { PrintColor.find_or_create_by!(name: name) }
  strength = ->(name) { PrintStrength.find_or_create_by!(name: name) }
  shelf = PrintPickupPlace.find_or_create_by!(name: "Print shelf")
  handed_over = PrintPickupPlace.find_by(handed_over: true) || PrintPickupPlace.create!(name: "Handed to them", handed_over: true)

  printer = lambda do |name, owner, model, bed, materials, nozzles: [ [ 0.4, "Brass" ] ], **attrs|
    record = s.upsert!(Printer, { name: name }, { owner: owner, model: model, bed_x: bed[0], bed_y: bed[1], bed_z: bed[2],
      taking_prints: true, active: true }.merge(attrs))
    if record.printer_nozzles.none?
      nozzles.each { |size, type| record.printer_nozzles.create!(size: size, print_nozzle_type: PrintNozzleType.find_or_create_by!(name: type)) }
    end
    materials.each { |row| PrinterMaterial.find_or_create_by!(printer: record, print_material: material.call(row)) }
    record
  end
  hall_printer = printer.call("Community Hall printer", nil, "Workshop 300", [ 300, 300, 330 ], %w[PLA PETG] + [ "TPU (flexible)" ],
    nozzles: [ [ 0.4, "Hardened" ], [ 0.2, "Stainless" ], [ 0.6, "Hardened" ] ],
    note: "Beside the workbench. Wipe the bed before you start.")
  liams_printer = printer.call("Liam's printer", liam, "Desktop 220", [ 220, 220, 250 ], %w[PLA PETG], nozzles: [ [ 0.4, "Stainless" ], [ 0.2, "Stainless" ] ])
  wes_printer = printer.call("Wes's mini", wes, "Mini 180", [ 180, 180, 180 ], %w[PLA])
  printer.call("Tara's printer", tara, "Enclosed 250", [ 250, 210, 210 ], %w[PETG ABS ASA], taking_prints: false,
    note: "Waiting for a new nozzle.")

  ella, isla, mia, quinn, uma, noah, jack = %w[Ella Isla Mia Quinn Uma Noah Jack].map { |first| s.person(first) }

  bracket = [ [ 0, 0 ], [ 60, 0 ], [ 60, 5 ], [ 5, 5 ], [ 5, 60 ], [ 0, 60 ] ]
  clip = [ [ 0, 0 ], [ 24, 0 ], [ 24, 18 ], [ 18, 18 ], [ 18, 14 ], [ 20, 14 ], [ 20, 4 ], [ 4, 4 ], [ 4, 14 ], [ 6, 14 ], [ 6, 18 ], [ 0, 18 ] ]
  hook = [ [ 0, 0 ], [ 30, 0 ], [ 30, 18 ], [ 25, 18 ], [ 25, 5 ], [ 5, 5 ], [ 5, 60 ], [ 0, 60 ] ]
  stand = [ [ 0, 0 ], [ 70, 0 ], [ 70, 12 ], [ 64, 12 ], [ 64, 5 ], [ 18, 5 ], [ 30, 60 ], [ 25, 60 ], [ 12, 5 ], [ 0, 5 ] ]
  tag = [ [ 0, 6 ], [ 6, 0 ], [ 50, 0 ], [ 50, 25 ], [ 6, 25 ], [ 0, 19 ] ]
  slot = [ [ 0, 0 ], [ 80, 0 ], [ 80, 20 ], [ 43, 20 ], [ 43, 8 ], [ 37, 8 ], [ 37, 20 ], [ 0, 20 ] ]
  wide_slot = slot.map { |x, y| [ { 37 => 35, 43 => 45 }.fetch(x, x), y ] }
  bar = ->(length, width) { [ [ 0, 0 ], [ length, 0 ], [ length, width ], [ 0, width ] ] }

  upload = lambda do |filename, body|
    ActionDispatch::Http::UploadedFile.new(tempfile: StringIO.new(body), filename: filename, type: "application/octet-stream")
  end

  # Runs a step as if it were that many days ago. The clock keeps running
  # from there, so entries written together stay in order.
  real_now = Time.method(:now)
  at = lambda do |days, hour = 9, min = 0, &step|
    ahead = s.clock.days_ago(days, hour: hour, min: min) - real_now.call
    Time.define_singleton_method(:now) { |**options| real_now.call(**options) + ahead }
    PrintQueue::Current.reset
    step.call
  ensure
    Time.define_singleton_method(:now, real_now)
    PrintQueue::Current.reset
  end

  # Builds a request once, by title, all or nothing; later runs leave it as
  # it is. Each part is [file name or nil, contents, attributes].
  titles = []
  made = 0
  scenario = lambda do |title, person, parts, purpose:, asked: 3, send: true, needed_by: (s.clock.date(12) if send), asap: false, &steps|
    titles << title
    next if PrintRequest.exists?(title: title)

    made += 1
    PrintRequest.transaction do
      print_request = at.call(asked, 18) do
        draft = actions.start_draft(by: person, attributes: { title: title, purpose: purpose, needed_by: needed_by, asap: asap })
        parts.each { |filename, body, attributes| actions.add_part(draft, attributes, by: person, upload: filename && upload.call(filename, body)) }
        actions.submit(draft, by: person) if send
        draft
      end
      steps&.call(print_request)
    end
  end
  take = ->(print_request, by, days, **options) { actions.take(print_request, by: by, expected_on: s.clock.date(days), **options) }

  # No notices go out while the feature is off (PrintQueue::EventNotices).
  s.setting :feature_print_queue, "false"
  begin
    scenario.call("Shelf pegs", ella, [ [ "shelf-peg.stl", models.stl(models.round(8), 30), { name: "Shelf peg", quantity: 8 } ] ],
      purpose: "Holds up the shelves in the supply closet.", asked: 1, send: false)

    scenario.call("Garden bed brackets", noah,
      [ [ "bed-corner.stl", models.stl(bracket, 40), { name: "Corner bracket", quantity: 4, print_material_id: material.call("PETG").id,
          print_strength_id: strength.call("Strong").id, orientation: "Flat side down", supports: "no",
          must_fit: "The 5 mm wall slides into a 6 mm groove." } ],
        [ "bed-rail.step", models.step(bar.call(280, 20), 10), { name: "Rail", quantity: 2, print_material_id: material.call("PETG").id,
          print_strength_id: strength.call("Strong").id } ] ],
      purpose: "Holds the raised garden beds together; stays outside all year.", asked: 2, needed_by: s.clock.date(6)) do |print_request|
      at.call(1, 12) { actions.set_do_first(print_request, by: tara) }
    end

    scenario.call("Walker cup holder", uma, [ [ nil, nil, { name: "Cup holder", url: "https://designs.example/walker-cup-holder" } ] ],
      purpose: "Clips to a walker so its owner can carry a drink.", asked: 2)

    scenario.call("Tent pole clips", mia,
      [ [ "tent-pole-clip.stl", models.stl(clip, 12), { name: "Tent pole clip", quantity: 20, print_material_id: material.call("PLA").id,
        print_color_id: color.call("Red").id, print_strength_id: strength.call("Normal").id } ] ],
      purpose: "Replaces the broken clips on the event tents.", asked: 4, needed_by: s.clock.date(8)) do |print_request|
      at.call(3, 9) { actions.follow(print_request, by: uma) }
      part = print_request.print_parts.first
      shares = at.call(3, 19) { take.call(print_request, liam, 2, parts: { part.id => 12 }, printer: liams_printer) }
      at.call(2, 17) { take.call(print_request, wes, 3, parts: { part.id => 5 }, printer: wes_printer) }
      at.call(1, 20) { actions.start(shares.first, by: liam, material: material.call("PETG"), color: color.call("Black"), grams: 26, filament_owner: "group") }
    end

    scenario.call("Sign holder", quinn,
      [ [ "sign-holder.3mf", models.threemf(slot, 30), { name: "Sign holder", quantity: 2, print_color_id: color.call("White").id,
        must_fit: "The slot holds a foam board sign." } ] ],
      purpose: "Stands up the welcome signs at the front table.", asked: 5) do |print_request|
      print = at.call(4, 18) { take.call(print_request, liam, 1, printer: hall_printer) }.first
      at.call(3, 18) { actions.start(print, by: liam) }
      at.call(2, 8) do
        actions.replace_file(print_request.print_parts.first, upload.call("sign-holder-wider.3mf", models.threemf(wide_slot, 30)), by: quinn)
        actions.comment(print_request, by: quinn, comment: "The new boards are thicker, so version 2 has a wider slot.")
      end
    end

    scenario.call("Drawer pulls", jack,
      [ [ "drawer-pull.stl", models.stl(models.round(1.25), 1), { name: "Drawer pull", quantity: 6, units: "inches",
        print_material_id: material.call("PLA").id, print_color_id: color.call("Black").id } ] ],
      purpose: "The supply cabinet's knobs keep breaking off.", asked: 6) do |print_request|
      print = at.call(5, 17) { take.call(print_request, wes, 1, printer: wes_printer) }.first
      at.call(4, 17) { actions.start(print, by: wes, color: color.call("Blue"), grams: 52, filament_owner: "own") }
      at.call(3, 7) { actions.printed(print, by: wes, good: 4, rest: :again, grams: 38) }
      again = print_request.print_jobs.reload.find(&:taken?)
      at.call(1, 17) { actions.start(again, by: wes) }
    end

    scenario.call("Game pieces", ella,
      [ [ "game-piece.stl", models.stl(models.round(25, 6), 8), { name: "Game piece", quantity: 10, print_material_id: material.call("PLA").id,
        print_strength_id: strength.call("Just for looks").id } ] ],
      purpose: "Missing pieces for the board games in the youth room.", asked: 10) do |print_request|
      at.call(9, 19) { take.call(print_request, liam, -5, printer: liams_printer) }
      at.call(2, 16) { actions.comment(print_request, by: ella, comment: "Any news on these? Game night is coming up.") }
    end

    scenario.call("Key tags", ella,
      [ [ "key-tag.stl", models.stl(tag, 3), { name: "Key tag", quantity: 5, print_material_id: material.call("PLA").id,
        print_color_id: color.call("Blue").id, finishing: "Smooth the edges; they go in pockets." } ] ],
      purpose: "Labels for the building keys.", asked: 6, needed_by: s.clock.date(4), asap: true) do |print_request|
      at.call(6, 19) { actions.add_file(print_request.print_parts.first, upload.call("key-tag-drawing.png", models.png(tag)), by: ella) }
      prints = at.call(5, 18) { take.call(print_request, vic, 1, printer: hall_printer) }
      at.call(4, 18) { actions.start(prints.first, by: vic, material: material.call("PLA"), grams: 22, filament_owner: "group") }
      at.call(3, 9) { actions.printed(prints.first, by: vic) }
      at.call(1, 18) { actions.drop_off(prints, by: vic, place: shelf) }
    end

    scenario.call("Phone stand", ella, [ [ "phone-stand.3mf", models.threemf(stand, 50), { name: "Phone stand", quantity: 1 } ] ],
      purpose: "Holds the phone we film workshops with.", asked: 3) do |print_request|
      at.call(2, 19) { actions.ask_for_changes(print_request, by: liam, comment: "The upright is too thin and will snap. Can you make it 8 mm thick?") }
    end

    scenario.call("Chair feet", ella,
      [ [ "chair-foot.stl", models.stl(models.round(32), 12), { name: "Chair foot", quantity: 4, print_material_id: material.call("TPU (flexible)").id,
        print_color_id: color.call("Black").id } ] ],
      purpose: "Stops the hall chairs from scratching the floor.", asked: 9) do |print_request|
      print = at.call(8, 18) { take.call(print_request, vic, -5, printer: hall_printer) }.first
      at.call(6, 18) { actions.printed(print, by: vic, grams: 41.5, filament_owner: "group") }
      at.call(5, 18) { actions.drop_off(print, by: vic, place: shelf) }
      at.call(4, 17) { actions.collect(print, by: ella) }
      at.call(2, 12) { actions.problem(print, by: ella, quantity: 1, comment: "One cracked the first time someone sat down.", fix: :again) }
    end

    scenario.call("Coat hook", isla,
      [ [ "coat-hook.step", models.step(hook, 15), { name: "Coat hook", quantity: 3, print_strength_id: strength.call("Strong").id } ] ],
      purpose: "More places to hang coats by the back door.", asked: 8) do |print_request|
      print = at.call(7, 18) { take.call(print_request, liam, -4, printer: liams_printer) }.first
      at.call(5, 18) { actions.start(print, by: liam, material: material.call("PETG"), color: color.call("Black"), grams: 54, filament_owner: "own") }
      at.call(4, 9) { actions.printed(print, by: liam) }
      at.call(4, 18) { actions.drop_off(print, by: liam, place: shelf) }
      at.call(2, 17) { actions.problem(print, by: isla, comment: "The hook is too shallow; coats slide off.", fix: :design) }
    end

    scenario.call("Cable clips", quinn,
      [ [ "cable-clip.3mf", models.threemf(clip, 8), { name: "Cable clip", quantity: 12, print_material_id: material.call("PLA").id } ] ],
      purpose: "Keeps the projector cable off the floor.", asked: 20) do |print_request|
      at.call(19, 12) { actions.follow(print_request, by: noah) }
      print = at.call(18, 18) { take.call(print_request, wes, -15, printer: wes_printer) }.first
      at.call(17, 18) { actions.start(print, by: wes) }
      at.call(16, 8) { actions.printed(print, by: wes, grams: 30, filament_owner: "own") }
      at.call(15, 18) { actions.drop_off(print, by: wes, place: handed_over) }
    end

    scenario.call("Spool holder", vic, [ [ "spool-holder.stl", models.stl(bar.call(90, 60), 12), { name: "Spool holder", quantity: 1 } ] ],
      purpose: "Keeps filament off the workbench.", asked: 14) do |print_request|
      print = at.call(13, 18) { take.call(print_request, liam, -10, printer: hall_printer) }.first
      at.call(11, 18) { actions.printed(print, by: liam) }
      at.call(10, 18) { actions.drop_off(print, by: liam, place: shelf) }
      at.call(9, 18) { actions.collect(print, by: vic) }
    end

    scenario.call("Trophy", jack, [ [ "trophy.stl", models.stl(models.round(60, 5), 150), { name: "Trophy", quantity: 25 } ] ],
      purpose: "One for everyone in my bowling league.", asked: 7) do |print_request|
      at.call(6, 12) { actions.decline(print_request, by: tara, comment: "We only print things for Northwind. Try the public library's printer.") }
    end

    scenario.call("Bookends", mia, [ [ "bookend.stl", models.stl(bracket, 60), { name: "Bookend", quantity: 2 } ] ],
      purpose: "For the shelf in the reading corner.", asked: 6) do |print_request|
      at.call(5, 18) { take.call(print_request, vic, 1, printer: hall_printer) }
      at.call(4, 12) { actions.cancel(print_request, by: mia, comment: "Someone donated a pair.") }
    end
  ensure
    s.enable_feature :print_queue
  end

  # Sizes normally come from a background job; read them now so they show
  # without a worker.
  readable = PrintFile.where(size_x: nil).select { |file| file.size_readable? && titles.include?(file.print_part.print_request.title) }
  readable.each { |file| PrintQueue::ReadPartSizeJob.perform_now(file) }

  s.report "#{made} 3D print requests (#{PrintRequest.count} in all), #{Printer.count} printers, #{team.memberships.count} people on the 3D Print Team"
  # Later loads may find them moved on: nightly jobs clear old drafts and
  # count prints as picked up, and people try things.
  if made == titles.size
    s.expect("each request loads once") { PrintRequest.where(title: titles).group(:title).count.values == [ 1 ] * titles.size }
    s.expect("a parent who isn't a member can't ask") { !PrintQueue::Access.new(s.login(:parent1)).may_ask? }
    s.expect("every request state is present") { PrintRequest.statuses.keys.all? { |status| PrintRequest.where(status: status).exists? } }
    s.expect("every print state is present") { PrintJob.statuses.keys.all? { |status| PrintJob.where(status: status).exists? } }
    s.expect("every STL and 3MF has its size") { readable.none? { |file| file.reload.size_x.nil? } }
    s.expect("a print is overdue and one was started from an old version") do
      PrintJob.overdue.exists? && PrintJob.in_hand.any?(&:from_old_version?)
    end
    s.expect("Ella has a request to update, one to pick up, and Liam has a late print") do
      PrintQueue::WaitingOn.new(ella).todos.map(&:kind).to_set == Set[:update, :collect] &&
        PrintQueue::WaitingOn.new(liam).todos.map(&:kind) == [ :overdue ]
    end
  end
end
