require "test_helper"
require "support/print_queue_world"

class PrintQueue::FilesControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include PrintQueueWorld

  setup do
    host! "localhost"
    @world = build_print_queue_world
  end

  def download(file, as:)
    sign_out :user
    sign_in as.user if as
    get print_queue_file_path(file)
  end

  test "a download is always an attachment of plain bytes, named for what it is" do
    with_print_queue(@world) do
      part = open_print_request(@world, parts: [ { name: "Camera bracket", quantity: 4, print_material_id: PrintMaterial.find_by!(name: "PETG").id } ]).print_parts.first
      file = part.current_file
      # Even if something later labels the stored file as another type.
      file.file.blob.update!(content_type: "text/html")
      download(file, as: @world.printer_a)

      assert_response :success
      assert_equal "application/octet-stream", response.media_type
      assert_equal "nosniff", response.headers["X-Content-Type-Options"]
      assert_match(/\Aattachment; filename="Camera-bracket-v1-x4-PETG.stl"/, response.headers["Content-Disposition"])
      assert_equal "684", response.headers["Content-Length"]
      assert_match(/no-store/, response.headers["Cache-Control"])
      assert_equal file_fixture("print_queue/cube-binary.stl").binread, response.body.b
    end
  end

  test "an extra and an old version download too" do
    with_print_queue(@world) do
      part = open_print_request(@world).print_parts.first
      old = part.current_file
      PrintQueue::Actions.replace_file(part, print_upload("cube.3mf"), by: @world.requester)
      extra = PrintQueue::Actions.add_file(part, print_upload("drawing.pdf"), by: @world.requester)

      download(old, as: @world.teammate)
      assert_match(/Bracket-v1-x1.stl/, response.headers["Content-Disposition"])
      download(extra, as: @world.teammate)
      assert_equal "application/octet-stream", response.media_type
      assert_match(/\Aattachment; filename="Bracket-drawing.pdf"/, response.headers["Content-Disposition"])
    end
  end

  test "each download checks who's asking" do
    with_print_queue(@world) do
      sent = open_print_request(@world).print_parts.first.current_file
      draft = draft_print_request(@world).print_parts.first.current_file

      (@world.people - [ @world.guardian ]).each do |person|
        download(sent, as: person)
        assert_response :success, person.first_name
      end
      download(sent, as: @world.guardian)
      assert_response :not_found
      download(sent, as: nil)
      assert_redirected_to new_user_session_path

      download(draft, as: @world.requester)
      assert_response :success
      [ @world.teammate, @world.admin, @world.printer_a ].each do |person|
        download(draft, as: person)
        assert_response :not_found, person.first_name
      end
    end
  end

  test "someone who leaves loses their downloads" do
    with_print_queue(@world) do
      file = open_print_request(@world).print_parts.first.current_file
      download(file, as: @world.printer_a)
      assert_response :success

      leave_team(@world.printer_a, @world.printing)
      download(file, as: @world.printer_a)
      assert_response :not_found
    end
  end

  test "a cleared file says so" do
    with_print_queue(@world) do
      file = open_print_request(@world).print_parts.first.current_file
      file.file.purge
      download(file, as: @world.requester)

      assert_redirected_to print_queue_requests_path
      assert_equal "cube-binary.stl isn't kept here any more.", flash[:alert]
      assert PrintFile.exists?(file.id)
    end
  end

  test "nothing while the feature is off" do
    file = with_print_queue(@world) { open_print_request(@world).print_parts.first.current_file }
    with_print_queue(@world, feature_print_queue: "false") do
      download(file, as: @world.requester)
      assert_redirected_to root_path

      get print_queue_file_path(file), headers: { "Sec-Purpose" => "prefetch" }
      assert_response :forbidden
    end
  end
end
