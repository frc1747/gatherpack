require "application_system_test_case"
require "support/print_queue_world"

# Asking for a 3D print and following it, at phone and desktop width.
class PrintQueueRequestsTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers
  include PrintQueueWorld

  WIDTHS = { "phone" => [ 390, 844 ], "desktop" => [ 1400, 1000 ] }.freeze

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

  WIDTHS.each do |name, size|
    test "asks with two files, #{name}" do
      with_forgery_protection do
        with_print_queue(@world) do
          visit_as @world.requester, new_print_queue_request_path, size

          # Files start the draft; what's typed next joins it.
          attach_file "Drop your files here, or choose them.", [ fixture("cube-binary.stl"), fixture("cube.3mf") ]
          assert_selector "[data-part]", count: 2
          assert_no_selector "[data-upload-name]"
          within first("[data-part]") do
            fill_in "Name", with: "Camera bracket"
            fill_in "How many?", with: "4"
            select "PETG", from: "Material"
          end
          fill_in "What's it for?", with: "Holds the camera on the robot; takes hits"
          choose "Pick a date"
          assert_field "Needed by"
          choose "This week"
          assert_no_field "Needed by"
          wait_until { PrintRequest.find_by(requested_by: @world.requester)&.purpose.present? }
          assert_text "Draft saved"
          assert_no_overflow
          screenshot "form-#{name}"
          click_button "Send request"

          assert_text "Request sent"
          assert_text "Waiting for someone to print it"
          print_request = PrintRequest.find_by!(requested_by: @world.requester)
          assert print_request.open?
          assert_equal [ [ "Camera bracket", 4 ], [ "cube", 1 ] ], print_request.print_parts.map { |part| [ part.name, part.quantity ] }
          assert_equal Date.current.end_of_week, print_request.needed_by
        end
      end
    end

    test "replaces a file after printing started and has them printed again, #{name}" do
      with_print_queue(@world) do
        print = print_at(@world, :printing, quantity: 2)
        print_request = print.print_part.print_request
        PrintQueue::Actions.comment(print_request, by: @world.printer_a, comment: "First one is on the bed now.")
        visit_as @world.requester, print_queue_request_path(print_request), size
        assert_no_overflow
        screenshot "request-#{name}"

        unfold "Replace the file"
        assert_text "Some are already printed from version 1. Print those again?"
        assert_checked_field "No"
        attach_file "New version", fixture("cube-text.stl")
        choose "Yes"
        click_button "Save"

        assert_text "Version 2 added"
        assert_text "Waiting for someone to print it"
        assert_text "Replaced by version 2"
        assert_selector ".badge", text: "Old"
        assert print.reload.rejected?
      end
    end

    test "reports a problem both ways, #{name}" do
      with_print_queue(@world) do
        print = print_at(@world, :ready, quantity: 3)
        print_request = print.print_part.print_request
        visit_as @world.requester, print_queue_request_path(print_request), size

        report_problem quantity: 1, comment: "Split along a layer", fix: "Print it again"
        assert_text "1 to print"
        assert_equal 1, print_request.reload.still_to_print

        report_problem quantity: 2, comment: "The holes are too small", fix: "I'll fix the design"
        assert_text "waiting for a new file"
        assert print_request.print_parts.first.reload.waiting_for_file?
        assert_empty PrintRequest.to_take
        # The way to add the new file is already open.
        attach_file "New version", fixture("cube.3mf")
        click_button "Save"
        assert_text "Version 2 added"
        assert_equal [ print_request ], PrintRequest.to_take.to_a
      end
    end

    test "says they got it, #{name}" do
      with_print_queue(@world) do
        print = print_at(@world, :ready)
        visit_as @world.requester, print_queue_request_path(print.print_part.print_request), size
        assert_text "Ready to pick up · Print shelf"
        click_button "Got it"
        assert_text "Done"
        assert_no_button "Got it"
        assert print.print_part.print_request.reload.done?
      end
    end
  end

  test "a refused file says why, stops the sending once, and doesn't get in the way of the next" do
    with_print_queue(@world) do
      visit_as @world.requester, new_print_queue_request_path, WIDTHS["phone"]
      attach_file "Drop your files here, or choose them.", [ fixture("sliced.3mf"), fixture("cube.3mf") ]
      assert_text "This file is already sliced for one printer. Upload the 3MF, STL or STEP instead."
      assert_selector "[data-part]", count: 1
      fill_in "What's it for?", with: "Test"
      click_button "Send request"
      assert_text "Request sent"
    end
  end

  test "a link, an extra file and Remove all save themselves" do
    with_print_queue(@world) do
      visit_as @world.requester, new_print_queue_request_path, WIDTHS["phone"]
      unfold "Add a part with a link instead"
      fill_in "Link", with: "models.example/part"
      click_button "Add part"
      assert_text "Name can't be blank"
      fill_in "Name", with: "Knob"
      click_button "Add part"
      assert_selector "[data-part]", count: 1
      unfold "More details"
      # Typed but not saved yet when the part's fields are swapped.
      fill_in "Finishing", with: "Sand the top"
      attach_file "Extra files (a drawing or photo)", fixture("drawing.pdf")
      assert_text "drawing.pdf"
      assert_field "Finishing", with: "Sand the top"
      wait_until { PrintPart.find_by(name: "Knob").finishing == "Sand the top" }
      assert_equal 1, PrintPart.find_by(name: "Knob").print_files.count
      find("button[aria-label='Remove drawing.pdf']").click
      assert_no_text "drawing.pdf"
      find("button[aria-label='Remove Knob']").click
      assert_no_selector "[data-part]"
      assert_empty PrintRequest.find_by!(requested_by: @world.requester).print_parts
    end
  end

  test "Close right after typing saves first; with nothing typed there's no draft" do
    with_print_queue(@world) do
      visit_as @world.requester, new_print_queue_request_path, WIDTHS["phone"]
      click_on "Close"
      assert_current_path print_queue_requests_path
      assert_empty PrintRequest.where(requested_by: @world.requester)
      visit new_print_queue_request_path
      fill_in "What's it for?", with: "Spare gear"
      click_on "Close"
      assert_current_path print_queue_requests_path
      assert_equal "Spare gear", PrintRequest.find_by!(requested_by: @world.requester).purpose
    end
  end

  private

  def visit_as(person, path, size)
    page.driver.browser.manage.window.resize_to(*size)
    sign_in person.user
    visit path
  end

  # By keyboard: the page scrolls smoothly, and a click during that misses.
  def unfold(text)
    find("summary", text: text).send_keys(:enter)
  end

  def report_problem(quantity:, comment:, fix:)
    unfold "Report a problem"
    fill_in "How many?", with: quantity
    fill_in "What's wrong?", with: comment
    choose fix
    click_button "Report problem"
    assert_text comment
  end

  def fixture(name)
    file_fixture("print_queue/#{name}").to_s
  end

  # Nothing sticks out sideways.
  def assert_no_overflow
    assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, evaluate_script("window.innerWidth")
  end

  def wait_until(&block)
    Timeout.timeout(Capybara.default_max_wait_time * 3) { sleep 0.1 until block.call }
  end

  # Off in tests by default. With it on, the form's token was made for
  # creating; later saves, uploads and Send must still pass.
  def with_forgery_protection
    was = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = was
  end

  # SCREENSHOTS=dir keeps a picture of the page, from its top.
  def screenshot(name)
    return if ENV["SCREENSHOTS"].blank?

    execute_script("window.scrollTo({ top: 0, behavior: 'instant' })")
    page.save_screenshot(File.join(ENV["SCREENSHOTS"], "591-#{name}.png"))
  end
end
