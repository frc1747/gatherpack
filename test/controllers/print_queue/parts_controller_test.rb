require "test_helper"
require "support/print_queue_world"

# The request form's part and file actions, with and without script.
class PrintQueue::PartsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include PrintQueueWorld

  JSON_ANSWER = { "Accept" => "application/json" }.freeze

  setup do
    host! "localhost"
    @world = build_print_queue_world
  end

  def as(person)
    sign_out :user
    sign_in person.user if person
  end

  test "a dropped file becomes a part named after it, and its fields come back" do
    with_print_queue(@world) do
      draft = draft_print_request(@world, parts: [])
      as @world.requester
      post print_queue_request_files_path(draft), params: { file: print_upload("cube-binary.stl", as: "camera bracket.stl") }, headers: JSON_ANSWER
      assert_response :success
      part = draft.reload.print_parts.sole
      assert_equal "camera bracket", part.name
      assert_equal part.id, response.parsed_body["id"]
      assert_match "print_request[parts][#{part.id}][name]", response.parsed_body["html"]
    end
  end

  test "a refused file says why" do
    with_print_queue(@world) do
      draft = draft_print_request(@world, parts: [])
      as @world.requester
      { print_upload("cube-binary.stl", as: "plate.gcode") => /already sliced for one printer/,
        print_upload("cube-binary.stl", as: "plate.sldprt") => /Export this as STEP/,
        print_upload("not-a-model.zip", as: "part.3mf") => /doesn't look like a 3MF/,
        print_upload("drawing.png") => /Upload an STL, 3MF or STEP file/ }.each do |upload, message|
        post print_queue_request_files_path(draft), params: { file: upload }, headers: JSON_ANSWER
        assert_response :unprocessable_entity
        assert_match message, response.parsed_body["errors"].sole
      end
      post print_queue_request_files_path(draft), headers: JSON_ANSWER
      assert_equal [ "Choose a file." ], response.parsed_body["errors"]
      assert_empty draft.reload.print_parts

      post print_queue_request_files_path(draft), params: { file: print_upload("sliced.3mf") }
      assert_match(/already sliced/, flash[:alert])
    end
  end

  test "a part with a link is added, changed and removed" do
    with_print_queue(@world) do
      draft = draft_print_request(@world, parts: [])
      as @world.requester
      post print_queue_request_parts_path(draft), params: { part: { url: "javascript:alert(1)", name: "Knob" } }, headers: JSON_ANSWER
      assert_match(/must be a web link/, response.parsed_body["errors"].sole)
      post print_queue_request_parts_path(draft), params: { part: { url: "models.example/1", name: "Knob" } }, headers: JSON_ANSWER
      part = draft.reload.print_parts.sole
      patch print_queue_request_part_path(draft, part), params: { part: { quantity: "3", waiting_for_file: true } }
      assert_redirected_to edit_print_queue_request_path(draft)
      assert_equal [ 3, false ], part.reload.values_at(:quantity, :waiting_for_file)
      delete print_queue_request_part_path(draft, part), headers: JSON_ANSWER
      assert_equal part.id, response.parsed_body["id"]
      assert_empty draft.reload.print_parts
    end
  end

  test "replacing a draft's file keeps one version; a sent one's makes version 2" do
    with_print_queue(@world) do
      draft = draft_print_request(@world)
      part = draft.print_parts.first
      as @world.requester
      post replace_print_queue_request_part_files_path(draft, part), params: { file: print_upload("cube.3mf") }, headers: JSON_ANSWER
      assert_response :success
      assert_equal [ [ "cube.3mf", 1 ] ], part.reload.print_files.map { |file| [ file.filename, file.version ] }

      PrintQueue::Actions.submit(draft, by: @world.requester)
      post replace_print_queue_request_part_files_path(draft, part), params: { file: print_upload }
      assert_redirected_to print_queue_request_path(draft)
      follow_redirect!
      assert_select ".badge", "Old"
      assert_equal 2, part.reload.current_file.version
    end
  end

  test "the form asks about those already printed, and does what's chosen" do
    with_print_queue(@world) do
      { "0" => "printing", "1" => "rejected", nil => "printing" }.each do |answer, status|
        print = print_at(@world, :printing)
        part = print.print_part
        as @world.requester
        get print_queue_request_path(part.print_request)
        assert_select ".screen-inline-confirm p", "Some are already printed from version 1. Print those again?"
        assert_select "input[name=?][value='0'][checked]", "reprint[#{part.id}]"
        post replace_print_queue_request_part_files_path(part.print_request, part),
          params: { file: print_upload("cube.3mf"), reprint: answer && { part.id => answer } }.compact
        assert_equal status, print.reload.status
        get print_queue_request_path(part.print_request)
        assert_response :success
      end
      taken = print_at(@world, :taken)
      get print_queue_request_path(taken.print_part.print_request)
      assert_select ".screen-inline-confirm", count: 0
    end
  end

  test "extras are added and removed; a sent request's model can't be" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      part = print_request.print_parts.first
      as @world.requester
      post print_queue_request_part_files_path(print_request, part), params: { file: print_upload("drawing.pdf") }, headers: JSON_ANSWER
      extra = part.reload.extra_files.sole
      assert_match "drawing.pdf", response.parsed_body["html"]
      delete print_queue_file_path(extra), headers: JSON_ANSWER
      assert_empty part.reload.extra_files
      delete print_queue_file_path(part.current_file)
      assert_redirected_to root_path
      assert part.reload.current_file
    end
  end

  test "nobody else touches the parts or files" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      part = print_request.print_parts.first
      extra = PrintQueue::Actions.add_file(part, print_upload("drawing.pdf"), by: @world.requester)
      PrintQueue::Actions.follow(print_request, by: @world.follower)
      [ @world.follower, @world.teammate, @world.printer_a, @world.print_manager, @world.admin, @world.guardian, nil ].each do |person|
        as person
        [ -> { post print_queue_request_files_path(print_request), params: { file: print_upload } },
          -> { post print_queue_request_parts_path(print_request), params: { part: { name: "X", url: "https://models.example" } } },
          -> { patch print_queue_request_part_path(print_request, part), params: { part: { quantity: "9" } } },
          -> { delete print_queue_request_part_path(print_request, part) },
          -> { post print_queue_request_part_files_path(print_request, part), params: { file: print_upload("drawing.png") } },
          -> { post replace_print_queue_request_part_files_path(print_request, part), params: { file: print_upload } },
          -> { delete print_queue_file_path(extra) } ].each do |attempt|
          attempt.call
          assert_includes [ 302, 303, 404 ], response.status
        end
      end
      assert_equal [ 1, 2, 1 ], [ print_request.reload.print_parts.count, part.reload.print_files.count, part.quantity ]
    end
  end

  test "a part is only reached through its own request" do
    with_print_queue(@world) do
      mine = draft_print_request(@world)
      other = draft_print_request(@world)
      as @world.requester
      delete print_queue_request_part_path(mine, other.print_parts.first)
      assert_response :not_found
    end
  end
end
