require "test_helper"
require "support/print_queue_world"

class PrintQueue::FilesTest < ActiveSupport::TestCase
  include PrintQueueWorld

  setup { @world = build_print_queue_world }

  def actions
    PrintQueue::Actions
  end

  test "a file dropped on the form becomes a part named after it" do
    with_print_queue(@world) do
      draft = draft_print_request(@world, parts: [])
      part = actions.add_part(draft, by: @world.requester, upload: print_upload("cube-binary.stl", as: "camera-bracket.stl"))

      assert_equal "camera-bracket", part.name
      file = part.current_file
      assert_equal [ "camera-bracket.stl", 684, 1, @world.requester ], [ file.filename, file.byte_size, file.version, file.uploaded_by ]
      assert_equal "application/octet-stream", file.file.blob.content_type
      assert_equal file_fixture("print_queue/cube-binary.stl").binread, file.file.download
    end
  end

  test "bad files are refused before anything is kept" do
    with_print_queue(@world) do
      draft = draft_print_request(@world)
      part = draft.print_parts.first
      assert_no_difference [ "PrintFile.count", "PrintPart.count", "ActiveStorage::Blob.count" ] do
        assert_refused(/already sliced/) { actions.add_part(draft, by: @world.requester, upload: print_upload("sliced.3mf")) }
        assert_refused(/STL, 3MF or STEP/) { actions.add_part(draft, by: @world.requester, upload: print_upload("drawing.png")) }
        assert_refused(/STL, 3MF or STEP/) { actions.replace_file(part, print_upload("drawing.pdf"), by: @world.requester) }
        assert_refused(/Choose a file/) { actions.add_file(part, "a-signed-id", by: @world.requester) }
        assert_refused(/Replace it/) { actions.add_file(part, print_upload("cube.3mf"), by: @world.requester) }
        assert_refused { actions.add_file(part, print_upload("drawing.png"), by: @world.teammate) }
      end
    end
  end

  test "the name checked is the name stored" do
    with_print_queue(@world) do
      draft = draft_print_request(@world, parts: [])
      add = ->(name) { PrintQueue::Actions.add_part(draft, by: @world.requester, upload: print_upload(as: name)) }

      assert_refused(/already sliced/) { add.("part.gcode\u200B.stl") }
      assert_refused(/STL, 3MF or STEP/) { add.("\u202E.stl") }
      part = add.("C:\\my.gcode.exports\\bracket\u200B.stl")
      assert_equal [ "bracket", "bracket.stl", ".stl" ], [ part.name, part.current_file.filename, part.current_file.extension ]
    end
  end

  test "a file from a CAD program says what to do, whatever its extension" do
    with_print_queue(@world) do
      draft = draft_print_request(@world, parts: [])
      PrintQueue::FileCheck::CAD_EXTENSIONS.each do |extension|
        [ extension, extension.upcase ].each do |ending|
          assert_refused("Export this as STEP, then upload that.") { actions.add_part(draft, by: @world.requester, upload: print_upload(as: "plate#{ending}")) }
        end
      end
    end
  end

  test "a new link ends the wait for a file that was cleared" do
    with_print_queue(@world) do
      print = print_at(@world, :collected)
      part = print.print_part
      part.current_file.file.purge
      actions.problem(print, by: @world.requester, comment: "Snapped")
      assert part.reload.waiting_for_file?

      actions.edit_part(part, { note: "Coming soon" }, by: @world.requester)
      assert part.reload.waiting_for_file?
      actions.edit_part(part, { url: "https://cad.example/v2" }, by: @world.requester)
      assert_not part.reload.waiting_for_file?
      assert_equal 1, actions.take(part.print_request, by: @world.printer_a, expected_on: Date.current).size
    end
  end

  test "a part holds five files" do
    with_print_queue(@world) do
      part = draft_print_request(@world).print_parts.first
      4.times { actions.add_file(part, print_upload("drawing.png"), by: @world.requester) }
      assert_refused(/5 files/) { actions.add_file(part, print_upload("drawing.pdf"), by: @world.requester) }

      actions.remove_file(part.reload.extra_files.first, by: @world.requester)
      actions.add_file(part, print_upload("drawing.pdf"), by: @world.requester)
      assert_equal 5, part.reload.print_files.size
    end
  end

  test "a part with a link and five drawings has no room for a model" do
    with_print_queue(@world) do
      draft = draft_print_request(@world, parts: [ { name: "Bracket", file: nil, url: "https://cad.example/bracket" } ])
      part = draft.print_parts.first
      5.times { actions.add_file(part, print_upload("drawing.png"), by: @world.requester) }
      assert_refused(/5 files/) { actions.replace_file(part, print_upload, by: @world.requester) }

      actions.remove_file(part.reload.extra_files.first, by: @world.requester)
      actions.replace_file(part, print_upload, by: @world.requester)
      actions.replace_file(part, print_upload("cube.3mf"), by: @world.requester)
      assert_equal "cube.3mf", part.reload.current_file.filename
    end
  end

  test "print again is off however a form says no" do
    with_print_queue(@world) do
      print = print_at(@world, :printing)
      [ "0", "false", "", nil, false ].each do |no|
        actions.replace_file(print.print_part, print_upload("cube.3mf"), by: @world.requester, reprint: no)
        assert print.reload.printing?, no.inspect
        assert_equal false, print.print_part.print_request.events.last.field_changes["reprint"]
      end
      actions.replace_file(print.print_part, print_upload("cube.3mf"), by: @world.requester, reprint: "1")
      assert print.reload.rejected?
    end
  end

  test "replacing adds a version and marks the old one; a draft keeps only the latest" do
    with_print_queue(@world) do
      draft = draft_print_request(@world)
      part = draft.print_parts.first
      actions.replace_file(part, print_upload("cube-text.stl"), by: @world.requester)
      assert_equal [ [ "cube-text.stl", 1 ] ], part.reload.print_files.map { |file| [ file.filename, file.version ] }

      actions.submit(draft, by: @world.requester)
      actions.replace_file(part, print_upload("cube.3mf"), by: @world.requester)
      first, second = part.reload.print_files.to_a
      assert_equal [ [ 1, true ], [ 2, false ] ], [ first, second ].map { |file| [ file.version, file.old? ] }
      assert_equal second, part.current_file
      assert_refused(/Replace the file/) { actions.remove_file(second, by: @world.requester) }
    end
  end

  test "a new version after printing started: they keep going unless it's to be printed again" do
    with_print_queue(@world) do
      print = print_at(@world, :printing)
      actions.replace_file(print.print_part, print_upload("cube.3mf"), by: @world.requester)
      assert print.reload.printing?
      assert print.from_old_version?
      assert_equal [ @world.printer_a ], print.print_part.print_request.events.last.print_people

      actions.replace_file(print.print_part, print_upload("cube-text.stl"), by: @world.requester, reprint: true)
      assert_equal [ "rejected", "Replaced by version 3" ], [ print.reload.status, print.note ]
      assert_equal 1, print.print_part.reload.still_to_print
      assert_equal [ @world.printer_a ], print.print_part.print_request.events.last.print_people
    end
  end

  test "printing again leaves prints not started, and brings back collected ones" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "Bracket", quantity: 3 } ])
      part = print_request.print_parts.first
      collected = actions.take(print_request, by: @world.printer_a, expected_on: Date.current, parts: { part.id => 1 }).first
      actions.printed(collected, by: @world.printer_a)
      actions.drop_off(collected, by: @world.printer_a, place: handed_over_place)
      taken = actions.take(print_request, by: @world.printer_b, expected_on: Date.current, parts: { part.id => 1 }).first

      actions.replace_file(part, print_upload("cube.3mf"), by: @world.requester, reprint: true)
      assert_equal %w[rejected taken], [ collected.reload.status, taken.reload.status ]
      assert_equal 2, part.reload.still_to_print
      assert_equal [ @world.printer_a, @world.printer_b ].sort_by(&:id), print_request.events.last.print_people.sort_by(&:id)
    end
  end

  test "a print again after the files are cleared waits for a new one" do
    with_print_queue(@world) do
      print = print_at(@world, :collected)
      print.print_part.current_file.file.purge
      actions.problem(print, by: @world.requester, comment: "Snapped", fix: :again)

      assert print.print_part.reload.waiting_for_file?
    end
  end

  test "download names say what the file is" do
    with_print_queue(@world) do
      petg = PrintMaterial.find_by!(name: "PETG")
      print_request = open_print_request(@world, parts: [ { name: "Camera bracket", quantity: 4, print_material_id: petg.id }, { name: "支架" } ])
      bracket, other = print_request.print_parts.to_a
      actions.replace_file(bracket, print_upload("cube-text.stl", as: "final FINAL.STL"), by: @world.requester)
      extra = actions.add_file(bracket, print_upload("drawing.png", as: "Top view.png"), by: @world.requester)

      assert_equal "Camera-bracket-v2-x4-PETG.stl", bracket.reload.current_file.download_name
      assert_equal "Camera-bracket-Top-view.png", extra.download_name
      assert_equal "part-2-v1-x1.stl", other.current_file.download_name
    end
  end

  test "stored names lose folders, control characters and tricks" do
    assert_equal "passwd.stl", PrintFile.clean_name("../../etc/passwd.stl")
    assert_equal "part.stl", PrintFile.clean_name("C:\\Users\\me\\part.stl")
    assert_equal "gpj.stl", PrintFile.clean_name("\u202Egpj\u0000.stl")
    assert_equal "bad.stl", PrintFile.clean_name("ba\xFFd.stl")
    assert_equal "plate.catproduct", PrintFile.clean_name("plate.catproduct")
    assert_equal "plate.#{"x" * 15}", PrintFile.clean_name("plate.#{"x" * 40}")
    assert_equal 154, PrintFile.clean_name("#{"a" * 5000}.stl").length
  end
end
