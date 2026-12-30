require "application_system_test_case"
require "support/print_queue_world"
require "support/print_queue_models"

# A part's size arriving on the form, and its 3D view under an enforced
# content security policy.
class PrintQueuePreviewTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper
  include Devise::Test::IntegrationHelpers
  include PrintQueueWorld
  include PrintQueueModels

  PHONE = [ 390, 844 ].freeze
  DESKTOP = [ 1400, 1000 ].freeze
  NOT_SHOWN = "This file can't be shown here. Download it to look at it.".freeze

  # A browser of its own, which may draw 3D without a graphics card. Chrome
  # doesn't by itself, and a CI machine has none.
  unless ENV["CAPYBARA_SERVER_PORT"]
    driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ], options: { name: :selenium_3d } do |options|
      options.add_argument("--enable-unsafe-swiftshader")
    end
  end

  setup do
    # config.hosts allows localhost, not Capybara's default 127.0.0.1.
    @saved_host = [ Capybara.app_host, Capybara.always_include_port ]
    Capybara.app_host = "http://localhost"
    Capybara.always_include_port = true
    @world = build_print_queue_world
  end

  teardown do
    # The browser is shared with other system tests.
    page.driver.browser.manage.window.resize_to(1400, 1400)
    Capybara.app_host, Capybara.always_include_port = @saved_host
  end

  test "View in 3D draws an STL and a 3MF, and Close lets them go" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "Binary" }, { name: "Text", file: "cube-text.stl" }, { name: "Project", file: "cube.3mf" } ])
      perform_enqueued_jobs(only: PrintQueue::ReadPartSizeJob)
      with_enforced_policy do
        visit_as @world.printer_a, print_queue_request_path(print_request), DESKTOP
        assert_empty library_requests, "nothing is loaded until it's asked for"

        %w[Binary Text Project].each do |name|
          press "View #{name} in 3D"
          assert_selector "[role=img][aria-label='#{name} in 3D'] canvas"
          assert_operator colors_drawn, :>, 2, "#{name} is lit from one side"
          if name == "Project"
            execute_script("document.querySelector('canvas').scrollIntoView({ block: 'center', behavior: 'instant' })")
            sleep 0.3
            screenshot "preview-desktop"
          end
          assert_no_violations
          press "Close"
          assert_no_selector "canvas"
          assert_button text: "View in 3D", count: 3
        end
        assert_equal 1, library_requests.size
        assert_no_violations
      end
    end
  end

  # An upright L, lopsided every way, so each turn looks different.
  test "dragging turns a part every way, over the top and all the way round" do
    corner = three_mf(model_xml([ solid_box(1, 30, 6, 6), solid_box(2, 6, 14, 24) ], [ [ 1 ], [ 2 ] ]))
    with_print_queue(@world) do
      show_file(corner)
      start = drawing
      height = evaluate_script("document.querySelector('canvas').clientHeight")
      across = drag_model(height / 4, 0)
      assert_operator difference(start, across), :>, 0.02, "sideways"
      assert_operator difference(start, drag_model(-height / 4, 0)), :<, 0.005, "and back"

      # Over the top it keeps going: a half turn, then the rest of it.
      half = [ drag_model(0, height / 4), drag_model(0, height / 4) ].last
      assert_operator difference(start, half), :>, 0.02
      drag_model(0, height / 4)
      assert_operator difference(start, drag_model(0, height / 4)), :<, 0.005, "a full turn"
    end
  end

  test "a 3MF split over models that use the same ids draws each one's own part" do
    split = lambda do |path, object|
      %(<component p:path="/3D/Objects/#{path}.model" objectid="1"#{object}/>)
    end
    root = model_xml(%(<object id="1"><components>#{split.call("a", "")}#{split.call("b", ' transform="1 0 0 0 1 0 0 0 1 60 0 0"')}</components></object>), [ [ 1 ] ])
    file = three_mf(root, "3D/Objects/a.model" => model_xml(solid_box(1, 20, 20, 20), []), "3D/Objects/b.model" => model_xml(solid_box(1, 5, 5, 50), []))
    with_print_queue(@world) do
      show_file(file)
      assert_equal [ { "from" => [ 0, 0, 0 ], "to" => [ 20, 20, 20 ] }, { "from" => [ 60, 0, 0 ], "to" => [ 65, 5, 50 ] } ], meshes_of(file)["boxes"]
      assert_operator colors_drawn, :>, 2
      screenshot "split-desktop"
    end
  end

  test "a 3MF's parts are turned, slanted and nested as it says" do
    objects = [ solid_box(1, 10, 20, 30), components_object(2, [ [ 1, "2 0 0 0 1 0 0 0 1 0 0 0" ] ]) ]
    turn = "0 1 0 -1 0 0 0 0 1 100 0 0"
    slant = "1 0 0 1 1 0 0 0 1 0 0 0"
    with_print_queue(@world) do
      visit_as @world.requester, print_queue_requests_path, DESKTOP
      boxes = meshes_of(three_mf(model_xml(objects, [ [ 2, turn ], [ 1, slant ] ])))["boxes"]
      assert_equal [ { "from" => [ 80, 0, 0 ], "to" => [ 100, 20, 30 ] }, { "from" => [ 0, 0, 0 ], "to" => [ 30, 20, 30 ] } ], boxes

      twice = three_mf(model_xml([ solid_box(1, 1, 1, 1), solid_box(1, 9, 9, 9) ], [ [ 1 ] ]))
      assert_match "Two objects with one id", meshes_of(twice)["problem"]
      lattice = three_mf(model_xml(solid_box(1, 1, 1, 1).sub("</mesh>", "<beamlattice/></mesh>"), [ [ 1 ] ]))
      assert_match "lattice", meshes_of(lattice)["problem"]
    end
  end

  test "an object is read once, however often it's placed" do
    padded = solid_box(1, 1, 1, 1).sub("<mesh>") { "#{"<x/>" * 100_000}<mesh>" }
    with_print_queue(@world) do
      visit_as @world.requester, print_queue_requests_path, DESKTOP
      drawn = meshes_of(three_mf(model_xml(padded, [ [ 1 ] ] * 2000)))
      assert_equal 2000, drawn["boxes"].size
      assert_operator drawn["milliseconds"], :<, 3000
    end
  end

  test "a 3MF unpacks only the models it uses, and counts what they really take" do
    objects = (0...30).map { |index| "3D/Objects/#{index}.model" }
    component = ->(path) { %(<component p:path="/#{path}" objectid="1"/>) }
    # Every file in the zip is this one: an object of its own, padded to 5 MB,
    # and one that uses it from the next ones.
    model = ->(used) do
      model_xml([ solid_box(1, 1, 1, 1), %(<object id="2"><components>#{used.map(&component).join}</components></object>) ], [ [ 2 ] ]) + " " * 5.megabytes
    end
    names = [ "3D/3dmodel.model", *objects ]
    with_print_queue(@world) do
      visit_as @world.requester, print_queue_requests_path, DESKTOP
      assert_equal 3, meshes_of(lying_zip(names, model.call(objects.first(3))))["boxes"].size
      assert_match "Too many bytes", meshes_of(lying_zip(names, model.call(objects)))["problem"]
      assert_match "Two files with one name", meshes_of(lying_zip(names + [ "3D/3DModel.model" ], model.call([])))["problem"]
    end
  end

  test "a 3MF that unpacks to more than it says is stopped as it goes" do
    assert_equal 258 * 1000 + 1, Zlib::Inflate.new(-Zlib::MAX_WBITS).inflate(endless_deflate(1000)).bytesize
    with_print_queue(@world) do
      visit_as @world.requester, print_queue_requests_path, DESKTOP
      refused = meshes_of(lying_zip([ "3D/3dmodel.model" ], endless_deflate(2_000_000), compression: 8))
      assert_match "Too many bytes", refused["problem"]
      assert_operator refused["unpacked"], :<, 120.megabytes
      # One that's small enough opens, whatever it says.
      small = Zlib::Deflate.new(nil, -Zlib::MAX_WBITS).deflate(model_xml(solid_box(1, 1, 1, 1), [ [ 1 ] ]), Zlib::FINISH)
      assert_equal 1, meshes_of(lying_zip([ "3D/3dmodel.model" ], small, compression: 8))["boxes"].size
      assert meshes_of(lying_zip([ "3D/3dmodel.model" ], small.byteslice(0, 100), compression: 8))["problem"], "cut off"
    end
  end

  test "a 3MF whose zip is in the large form" do
    bytes = large_form_zip("3D/3dmodel.model", model_xml(solid_box(1, 1, 2, 3), [ [ 1 ] ]))
    assert_equal [ 1.0, 2.0, 3.0 ], PrintQueue::PartSize.read(model_upload(bytes, "a.3mf").path, "a.3mf")
    with_print_queue(@world) do
      visit_as @world.requester, print_queue_requests_path, DESKTOP
      assert_equal [ { "from" => [ 0, 0, 0 ], "to" => [ 1, 2, 3 ] } ], meshes_of(bytes)["boxes"]
    end
  end

  test "a text STL shows in any case, however it starts" do
    text = text_stl(box_corners(10, 20, 30).values_at(0, 1, 2, 3, 6, 7))
    with_print_queue(@world) do
      visit_as @world.requester, print_queue_requests_path, DESKTOP
      [ text, text.upcase, "\n      \t#{text}", text.gsub("\n", "\r\n").gsub(/^(?=vertex)/, "    ") ].each do |bytes|
        assert_equal [ 10.0, 20.0, 30.0 ], PrintQueue::PartSize.read(model_upload(bytes, "a.stl").path, "a.stl")
        assert_equal [ { "from" => [ 0, 0, 0 ], "to" => [ 10, 20, 30 ] } ], meshes_of(bytes, "stl")["boxes"]
      end
      assert_equal [ { "from" => [ 0, 0, 0 ], "to" => [ 3, 4, 5 ] } ], meshes_of(binary_stl(3, 4, 5, header: "solid part"), "stl")["boxes"]
      show_file text.upcase, "model.stl"
    end
  end

  test "a text STL whose triangles don't end is read once" do
    unended = text_stl([ [ 0, 0, 0 ], [ 1, 0, 0 ], [ 0, 1, 1 ] ]).sub("endsolid") { "#{"facet normal 0 0 0\n" * 200_000}endsolid" }
    with_print_queue(@world) do
      visit_as @world.requester, print_queue_requests_path, DESKTOP
      drawn = meshes_of(unended, "stl")
      assert_equal 1, drawn["boxes"].size
      assert_operator drawn["milliseconds"], :<, 3000
    end
  end

  test "a 3MF with too many tags is refused before it's read, over all its models" do
    tags = ->(count) { solid_box(1, 1, 1, 1) + "<x/>" * count }
    split = %(<object id="1"><components><component p:path="/3D/a.model" objectid="1"/><component p:path="/3D/b.model" objectid="1"/></components></object>)
    with_print_queue(@world) do
      visit_as @world.requester, print_queue_requests_path, DESKTOP
      assert_match "Too many tags", meshes_of(three_mf(model_xml(tags.call(1_100_000), [ [ 1 ] ])))["problem"]
      half = model_xml(tags.call(600_000), [])
      assert_match "Too many tags", meshes_of(three_mf(model_xml(split, [ [ 1 ] ]), "3D/a.model" => half, "3D/b.model" => half))["problem"]
      wide = solid_box(1, 1, 1, 1) + %(<x #{(1..60).map { |n| %(a#{n}="") }.join(" ")}/>) * 90_000
      assert_match "Too many attributes", meshes_of(three_mf(model_xml(wide, [ [ 1 ] ])))["problem"]
    end
  end

  test "a 3MF with many namespaces and many tags is refused before it's read" do
    crowded = ->(names, tags) { solid_box(1, 1, 1, 1) + "<x #{(1..names).map { |n| %(xmlns:a#{n}="u#{n}") }.join(" ")}>#{"<a1:x/>" * tags}</x>" }
    prefixed = %(<x #{(1..200).map { |n| %(a1:p#{n}="") }.join(" ")}/>)
    with_print_queue(@world) do
      visit_as @world.requester, print_queue_requests_path, DESKTOP
      assert_match "Too many lookups", meshes_of(three_mf(model_xml(crowded.call(2_000, 50_000), [ [ 1 ] ])))["problem"]
      # Few tags, with many attributes to look up.
      many = crowded.call(1_000, 0).sub("></x>") { ">#{prefixed * 500}</x>" }
      assert_match "Too many lookups", meshes_of(three_mf(model_xml(many, [ [ 1 ] ])))["problem"]
      # An ordinary large file's attributes have no prefix.
      plain = crowded.call(8, 0).sub("></x>") { ">#{'<x a="" b="" c="" d=""/>' * 600_000}</x>" }
      assert_equal 1, meshes_of(three_mf(model_xml(plain, [ [ 1 ] ])))["boxes"].size
      assert_equal 1, meshes_of(three_mf(model_xml(crowded.call(8, 50_000), [ [ 1 ] ])))["boxes"].size
    end
  end

  test "a 3MF with an endless transform is refused" do
    with_print_queue(@world) do
      visit_as @world.requester, print_queue_requests_path, DESKTOP
      assert_match "Not a transform", meshes_of(three_mf(model_xml([ solid_box(1, 1, 1, 1) ], [ [ 1, "1 " * 600 ] ])))["problem"]
    end
  end

  test "an object that can't be drawn isn't left out" do
    boolean = %(<object id="2"><booleanshape objectid="1"/></object>)
    empty = solid_box(2, 1, 1, 1).sub(%r{<triangles>.*</triangles>}, "<triangles/>")
    both = solid_box(2, 1, 1, 1).sub("<mesh>", '<components><component objectid="1"/></components><mesh>')
    with_print_queue(@world) do
      visit_as @world.requester, print_queue_requests_path, DESKTOP
      { boolean => "Not an object this can draw", empty => "A mesh without triangles", both => "Not an object this can draw" }.each do |object, problem|
        file = ->(items) { three_mf(model_xml([ solid_box(1, 9, 9, 9), object ], items)) }
        assert_match problem, meshes_of(file.call([ [ 1 ], [ 2 ] ]))["problem"]
        assert_equal 1, meshes_of(file.call([ [ 1 ] ]))["boxes"].size, "one that isn't placed doesn't matter"
      end
    end
  end

  test "no more triangles are placed than can be drawn" do
    many = solid_box(1, 1, 1, 1).sub(%r{<triangles>.*</triangles>}) { "<triangles>#{%(<triangle v1="0" v2="1" v3="2"/>) * 20_000}</triangles>" }
    with_print_queue(@world) do
      visit_as @world.requester, print_queue_requests_path, DESKTOP
      assert_match "Too many triangles", meshes_of(three_mf(model_xml(many, [ [ 1 ] ] * 1001)))["problem"]
      assert_equal 10, meshes_of(three_mf(model_xml(many, [ [ 1 ] ] * 10)))["boxes"].size
    end
  end

  test "a 3MF shows its own colors, and the plain one where it has a picture" do
    picture = %(<texture2d id="7" path="/3D/Textures/red.png" contenttype="image/png"/><texture2dgroup id="8" texid="7"><tex2coord u="0" v="0"/></texture2dgroup>)
    textured = three_mf(model_xml([ picture, solid_box(1, 20, 20, 20, attributes: 'pid="8" pindex="0"') ], [ [ 1 ] ]),
      "3D/Textures/red.png" => file_fixture("print_queue/drawing.png").binread)
    paints = %(<basematerials id="5"><base name="Red" displaycolor="#FF0000FF"/></basematerials>)
    painted = three_mf(model_xml([ paints, solid_box(1, 20, 20, 20, attributes: 'pid="5" pindex="0"') ], [ [ 1 ] ]))
    with_print_queue(@world) do
      show_file(textured)
      red, _, blue = brightest_drawn
      assert_operator blue, :>, red, "plain blue at once, before anything moves"

      show_file(painted)
      red, _, blue = brightest_drawn
      assert_operator red, :>, blue + 100
    end
  end

  test "the policy is really enforced" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      with_enforced_policy do
        visit_as @world.printer_a, print_queue_request_path(print_request), DESKTOP
        assert_button text: "View in 3D"
        execute_script("const script = document.createElement('script'); script.textContent = 'window.ranInline = true'; document.head.append(script)")
        assert_nil evaluate_script("window.ranInline")
        assert_not_empty evaluate_script("window.violations")
      end
    end
  end

  test "a file that can't be shown says so" do
    with_print_queue(@world) do
      deep = [ mesh_object(1, 1, 1, 1) ] + (2..12).map { |id| components_object(id, [ [ id - 1 ] ] * 10) }
      print_request = draft_print_request(@world, parts: [])
      { "Broken" => three_mf("not xml"), "Endless" => three_mf(model_xml(deep, [ [ 12 ] ])),
        "Unknown" => three_mf(model_xml(%(<object id="1"><booleanshape/></object>), [ [ 1 ] ])),
        "Crowded" => three_mf(model_xml(solid_box(1, 1, 1, 1) + "<x/>" * 1_100_000, [ [ 1 ] ])), "Empty" => binary_stl(0, 0, 0) }.each do |name, bytes|
        upload = model_upload(bytes, name == "Empty" ? "empty.stl" : "#{name}.3mf")
        PrintQueue::Actions.add_part(print_request, { name: name }, by: @world.requester, upload: upload)
      end
      visit_as @world.requester, print_queue_request_path(print_request), PHONE
      %w[Broken Endless Unknown Crowded Empty].each do |name|
        press "View #{name} in 3D"
        assert_text NOT_SHOWN
        assert_no_selector "canvas"
        press "Close"
        assert_no_text NOT_SHOWN
      end
    end
  end

  test "a large file asks first on a phone, and not on a desktop" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      perform_enqueued_jobs(only: PrintQueue::ReadPartSizeJob)
      print_request.print_parts.first.current_file.update_columns(byte_size: 34.megabytes)
      visit_as @world.printer_a, print_queue_request_path(print_request), PHONE
      press "View Bracket in 3D"
      assert_text "This file is 34 MB. Loading it here may be slow and use a lot of data."
      assert_no_selector "canvas"
      assert_empty library_requests
      press "Load it"
      assert_selector "canvas"
      assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, evaluate_script("window.innerWidth")
      execute_script("document.querySelector('canvas').scrollIntoView({ block: 'center', behavior: 'instant' })")
      sleep 0.3
      screenshot "preview-phone"

      visit_as @world.printer_a, print_queue_request_path(print_request), DESKTOP
      press "View Bracket in 3D"
      assert_selector "canvas"
    end
  end

  test "the size arrives on the form, and follows the units" do
    with_print_queue(@world) do
      Printer.create!(name: "Workshop printer", bed_x: 250, bed_y: 210, bed_z: 210)
      visit_as @world.requester, new_print_queue_request_path, PHONE
      file = File.join(Dir.mktmpdir, "clip.stl")
      File.binwrite(file, binary_stl(1, 2, 3))
      attach_file "Drop your files here, or choose them.", file
      assert_text "Reading the size…"
      perform_enqueued_jobs(only: PrintQueue::ReadPartSizeJob)
      assert_text "1 × 2 × 3 mm"
      assert_text "Fits: Workshop printer"
      assert_text "Is this file in inches?"
      screenshot "form-phone"

      press "Yes, inches"
      assert_text "25.4 × 50.8 × 76.2 mm"
      assert_no_text "Is this file in inches?"
      Timeout.timeout(10) { sleep 0.1 until PrintPart.order(:created_at).last.units == "inches" }
    end
  end

  test "To print shows sizes and what fits" do
    with_print_queue(@world) do
      Printer.create!(name: "Workshop printer", bed_x: 250, bed_y: 210, bed_z: 210)
      Printer.create!(name: "Desk printer", owner: @world.printer_a, bed_x: 120, bed_y: 120, bed_z: 120)
      perform_enqueued_jobs(only: PrintQueue::ReadPartSizeJob) do
        open_print_request(@world, title: "Small one")
        PrintQueue::Actions.submit(draft_print_request(@world, title: "Long one", parts: []).tap { |draft|
          PrintQueue::Actions.add_part(draft, {}, by: @world.requester, upload: model_upload(binary_stl(200, 40, 12.5), "rail.stl"))
        }, by: @world.requester)
      end
      visit_as @world.printer_a, print_queue_prints_path, PHONE
      find("button[aria-label$=' Long one']").click
      assert_text "200 × 40 × 12.5 mm"
      screenshot "to-print-phone"
      check "Fits my printers"
      assert_no_text "Long one"
      assert_text "Small one"
      assert_checked_field "Fits my printers"
      screenshot "to-print-filtered-phone"
    end
  end

  private

  def visit_as(person, path, size)
    page.driver.browser.manage.window.resize_to(*size)
    sign_in person.user
    visit path
    assert_selector "h1, h2"
    # From here on: the layout's own scripts and styles aren't what's tested.
    execute_script("window.violations = []; document.addEventListener('securitypolicyviolation', (event) => window.violations.push(event.violatedDirective + ' ' + event.blockedURI))")
    page.driver.browser.logs.get(:browser)
  end

  # By keyboard: the page scrolls smoothly, and a click during that misses.
  def press(name)
    find(:button, name, enable_aria_label: true).send_keys(:enter)
  end

  # Opens the preview of a file, on a request of its own.
  def show_file(bytes, name = "model.3mf")
    draft = draft_print_request(@world, parts: [])
    PrintQueue::Actions.add_part(draft, { name: "Model" }, by: @world.requester, upload: model_upload(bytes, name))
    visit_as @world.requester, print_queue_request_path(draft), DESKTOP
    press "View Model in 3D"
    assert_selector "canvas"
  end

  # { "boxes" => where each mesh of a file is, "milliseconds" => how long it
  # took } as the preview builds it, or { "problem" => why it
  # doesn't }, and "unpacked" => how many bytes came out of the zip.
  def meshes_of(bytes, type = "3mf")
    # A large file takes longer than a page does.
    script = <<~JS
      const [ encoded, type, done ] = arguments
      let unpacked = 0
      const read = window.usualRead ||= ReadableStreamDefaultReader.prototype.read
      ReadableStreamDefaultReader.prototype.read = async function () {
        const next = await read.call(this)
        unpacked += next.value?.length || 0
        return next
      }
      const bytes = Uint8Array.from(atob(encoded), (character) => character.charCodeAt(0))
      Promise.all([ import("print_queue/model_viewer"), import("three") ]).then(async ([ { readModel }, { Box3 } ]) => {
        const round = (point) => point.toArray().map((side) => Math.round(side * 1000) / 1000)
        const started = performance.now()
        const model = await readModel(bytes.buffer, type)
        const milliseconds = performance.now() - started
        const boxes = (model.isMesh ? [ model ] : model.children).map((mesh) => {
          const box = new Box3().setFromObject(mesh, true)
          return { from: round(box.min), to: round(box.max) }
        })
        done({ boxes, milliseconds, unpacked })
      }).catch((error) => done({ problem: String(error), unpacked }))
    JS
    Capybara.using_wait_time(30) { evaluate_async_script(script, Base64.strict_encode64(bytes), type) }
  end

  def library_requests
    evaluate_script("performance.getEntriesByType('resource').map((entry) => entry.name).filter((name) => /\\/three-/.test(name))")
  end

  # Drags from the middle of the canvas by so many pixels, and gives what it
  # then shows.
  def drag_model(across, down)
    page.driver.browser.action.move_to(find("canvas").native).click_and_hold
      .move_by((across / 2).round, (down / 2).round).move_by((across / 2).round, (down / 2).round).release.perform
    drawing
  end

  def drawing
    execute_script("document.querySelector('canvas').scrollIntoView({ block: 'center', behavior: 'instant' })")
    sleep 0.3
    find("canvas").native.screenshot_as(:base64)
  end

  # The part of two pictures' pixels that differ, 0 to 1.
  def difference(one, other)
    evaluate_async_script(<<~JS, one, other)
      const [ one, other, done ] = arguments
      const read = async (encoded) => {
        const image = Object.assign(new Image(), { src: `data:image/png;base64,${encoded}` })
        await image.decode()
        const context = Object.assign(document.createElement("canvas"), { width: image.width, height: image.height }).getContext("2d")
        context.drawImage(image, 0, 0)
        return context.getImageData(0, 0, image.width, image.height).data
      }
      Promise.all([ read(one), read(other) ]).then(([ a, b ]) => {
        let differ = 0
        for (let at = 0; at < a.length; at += 4) {
          if (Math.abs(a[at] - b[at]) + Math.abs(a[at + 1] - b[at + 1]) + Math.abs(a[at + 2] - b[at + 2]) > 40) differ++
        }
        done(differ / (a.length / 4))
      })
    JS
  end

  # How many colors are in the canvas's picture.
  def colors_drawn
    pixels_drawn.size
  end

  # The [ red, green, blue ] that stands out most: the part, not the page.
  def brightest_drawn
    pixels_drawn.max_by { |color| color.max - color.min }
  end

  # Each different color, seen through a screenshot: what's drawn isn't kept
  # for script to read.
  def pixels_drawn
    sleep 0.3
    encoded = find("canvas").native.screenshot_as(:base64)
    evaluate_async_script(<<~JS, encoded)
      const [ encoded, done ] = arguments
      const image = new Image()
      image.onload = () => {
        const canvas = Object.assign(document.createElement("canvas"), { width: image.width, height: image.height })
        const context = canvas.getContext("2d")
        context.drawImage(image, 0, 0)
        const pixels = new Uint32Array(context.getImageData(0, 0, image.width, image.height).data.buffer)
        done([ ...new Set(pixels) ].map((pixel) => [ pixel & 255, (pixel >> 8) & 255, (pixel >> 16) & 255 ]))
      }
      image.src = `data:image/png;base64,${encoded}`
    JS
  end

  # Errors from this page's own scripts, and anything the policy stopped,
  # since the page was ready.
  def assert_no_violations
    assert_empty evaluate_script("window.violations")
    errors = page.driver.browser.logs.get(:browser).select { |entry| entry.level == "SEVERE" }.map(&:message)
    assert_empty errors
  end

  # A policy as strict as a site could enforce: scripts only from the site,
  # or with the page's nonce; no eval, no workers from data or blobs. Where
  # the site has a setting for enforcing one, that has the last word.
  def with_enforced_policy(&block)
    return with_policy(&block) unless Settings.get(:csp_enforce)

    with_settings(csp_enforce: "true") { with_policy(&block) }
  end

  def with_policy
    policy = ActionDispatch::ContentSecurityPolicy.new do |rules|
      rules.default_src :self
      rules.object_src :none
      # The layout's own scripts from other hosts.
      rules.script_src :self, "https://cdnjs.cloudflare.com", "https://kit.fontawesome.com", "https://ka-f.fontawesome.com"
      rules.style_src :self, :unsafe_inline, "https:"
      rules.font_src :self, :data, "https:"
      rules.img_src :self, :https, :data, :blob
      rules.connect_src :self, "https:"
      rules.worker_src :self
    end
    settings = {
      ActionDispatch::ContentSecurityPolicy::Request::POLICY => policy,
      ActionDispatch::ContentSecurityPolicy::Request::POLICY_REPORT_ONLY => false,
      ActionDispatch::ContentSecurityPolicy::Request::NONCE_GENERATOR => ->(_) { SecureRandom.base64(16) },
      ActionDispatch::ContentSecurityPolicy::Request::NONCE_DIRECTIVES => %w[script-src]
    }
    env = Rails.application.env_config
    saved = env.slice(*settings.keys)
    env.merge!(settings)
    yield
  ensure
    settings.each_key { |key| saved.key?(key) ? env[key] = saved[key] : env.delete(key) }
  end

  # SCREENSHOTS=dir keeps a picture of the page.
  def screenshot(name)
    page.save_screenshot(File.join(ENV["SCREENSHOTS"], "594-#{name}.png")) if ENV["SCREENSHOTS"].present?
  end
end
