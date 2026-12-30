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
          fill_in_date "Due by", Date.current + 4
          check "ASAP"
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
          assert_equal [ Date.current + 4, true ], [ print_request.needed_by, print_request.asap ]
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
        assert_no_selector "summary", text: "Replace the file"
        click_button "Cancel"
        assert_no_text "Some are already printed from version 1."
        unfold "Replace the file"
        assert_text "Some are already printed from version 1. Print those again?"
        assert_checked_field "No"
        attach_file "New version", fixture("cube-text.stl")
        choose "Yes"
        click_button "Replace the file"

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
        click_button "Replace the file"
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

  test "a refused file says why, stops the sending once, and the second press sends" do
    with_print_queue(@world) do
      visit_as @world.requester, new_print_queue_request_path, WIDTHS["phone"]
      attach_file "Drop your files here, or choose them.", [ fixture("sliced.3mf"), fixture("cube.3mf") ]
      assert_text "This file is already sliced for one printer. Upload the 3MF, STL or STEP instead."
      assert_selector "[data-part]", count: 1
      fill_in "What's it for?", with: "Test"
      fill_in_date "Due by", Date.current
      click_button "Send request"
      assert_text "A file wasn't added."
      assert_equal "draft", request_of_requester.status
      click_button "Send request"
      assert_text "Request sent"
    end
  end

  test "a file refused while another is still uploading stops the sending too" do
    with_print_queue(@world) do
      visit_as @world.requester, new_print_queue_request_path, WIDTHS["phone"]
      fill_in "What's it for?", with: "Test"
      fill_in_date "Due by", Date.current
      hold_uploads_of "cube.3mf"
      attach_file "Drop your files here, or choose them.", [ fixture("sliced.3mf"), fixture("cube.3mf") ]
      assert_text "This file is already sliced for one printer."
      click_button "Send request"
      assert_text "Finishing the uploads first…"
      release_uploads
      assert_text "A file wasn't added."
      assert_selector "[data-part]", count: 1
      assert_text "This file is already sliced for one printer."
      assert_equal "draft", request_of_requester.status
      # The draft is saved, so nothing keeps Close here.
      click_on "Close"
      assert_current_path print_queue_requests_path
    end
  end

  test "what must be filled in is marked, and sending stops at the first one left empty" do
    with_print_queue(@world) do
      visit_as @world.requester, new_print_queue_request_path, WIDTHS["phone"]
      attach_file "Drop your files here, or choose them.", fixture("cube-binary.stl")
      assert_selector "[data-part]", count: 1
      [ "Name", "How many?", "What's it for?", "Due by" ].each { |label| assert_selector "label", text: "#{label} *", exact_text: true }

      focused = -> { page.evaluate_script("document.activeElement.id") }
      click_button "Send request"
      wait_until { focused.call == "print_request_purpose" }
      # Saving the draft asks for none of them.
      click_button "Save draft"
      assert_text "Saved"
      fill_in "What's it for?", with: "Test"
      click_button "Send request"
      wait_until { focused.call == "print_request_needed_by" }
      assert_equal "draft", request_of_requester.status

      fill_in_date "Due by", Date.current
      click_button "Send request"
      assert_text "Request sent"
    end
  end

  test "a field the browser stops the sending for doesn't stop the saving" do
    with_print_queue(@world) do
      visit_as @world.requester, new_print_queue_request_path, WIDTHS["phone"]
      attach_file "Drop your files here, or choose them.", fixture("cube-binary.stl")
      assert_selector "[data-part]", count: 1
      fill_in "What's it for?", with: "Test"
      fill_in_date "Due by", Date.current
      hold_uploads_of "cube.3mf"
      attach_file "Drop your files here, or choose them.", fixture("cube.3mf")
      click_button "Send request"
      assert_text "Finishing the uploads first…"
      fill_in "How many?", with: "0"
      release_uploads
      assert_selector "[data-part]", count: 2
      assert_equal "draft", request_of_requester.status

      within(first("[data-part]")) { fill_in "How many?", with: "3" }
      wait_until { request_of_requester.print_parts.first.quantity == 3 }
      click_button "Send request"
      assert_text "Request sent"
    end
  end

  test "Close saves again what couldn't be saved while the connection was down" do
    with_print_queue(@world) do
      visit_as @world.requester, new_print_queue_request_path, WIDTHS["phone"]
      assert_selector "[data-controller=print-queue-form]"
      execute_script("window.realFetch = window.fetch; window.fetch = () => Promise.reject(new TypeError('offline'))")
      check "ASAP"
      assert_text "Not saved yet: check your connection."
      click_on "Close"
      assert_text "Not saved yet: check your connection."
      assert_current_path new_print_queue_request_path
      execute_script("window.fetch = window.realFetch")
      click_on "Close"
      assert_current_path print_queue_requests_path
      assert request_of_requester.asap
    end
  end

  test "Remove on a sent request asks first" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "Left" }, { name: "Right" } ])
      visit_as @world.requester, edit_print_queue_request_path(print_request), WIDTHS["phone"]
      question = "Remove Left and its files? This happens right away and can't be undone."
      dismiss_confirm(question) { find("button[aria-label='Remove Left']").click }
      assert_selector "[data-part]", count: 2
      assert_equal 2, print_request.print_parts.count
      accept_confirm(question) { find("button[aria-label='Remove Left']").click }
      assert_selector "[data-part]", count: 1
      assert_equal %w[Right], print_request.print_parts.reload.map(&:name)
    end
  end

  test "Add a comment is its own box beside Ask for changes" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      visit_as @world.printer_a, print_queue_request_path(print_request, step: "ask_for_changes"), WIDTHS["desktop"]
      fill_in "Add a comment", with: "Looks good"
      assert_field "What needs to change?", with: ""
      click_button "Comment"
      assert_selector "#timeline blockquote", text: "Looks good"
      assert print_request.reload.open?
    end
  end

  test "the list has Columns, remembered, beside sorting over every page" do
    with_print_queue(@world) do
      open_print_request(@world)
      visit_as @world.requester, print_queue_requests_path, WIDTHS["desktop"]
      click_button "Columns"
      uncheck "Requester"
      assert_no_selector "th", text: "Requester"
      visit print_queue_requests_path(q: { s: "requested_by_name asc" })
      assert_selector "th", text: "State"
      assert_no_selector "th", text: "Requester"
      click_link "Due by"
      assert_current_path(/needed_by/)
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
      accept_confirm("Remove drawing.pdf from Knob?") { find("button[aria-label='Remove drawing.pdf']").click }
      assert_no_text "drawing.pdf"
      accept_confirm("Remove Knob?") { find("button[aria-label='Remove Knob']").click }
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

  # Typing in a date box depends on the browser's language, so set it whole.
  def fill_in_date(label, date)
    execute_script("arguments[0].value = arguments[1]; arguments[0].dispatchEvent(new Event('input', { bubbles: true }))", find_field(label), date.iso8601)
  end

  def request_of_requester
    PrintRequest.find_by!(requested_by: @world.requester)
  end

  # Keeps a file's upload from starting until release_uploads.
  def hold_uploads_of(name)
    execute_script(<<~JS, name)
      const held = arguments[0]
      const send = XMLHttpRequest.prototype.send
      window.heldUploads = []
      XMLHttpRequest.prototype.send = function (body) {
        if (body.get("file")?.name === held) window.heldUploads.push(() => send.call(this, body))
        else send.call(this, body)
      }
    JS
  end

  def release_uploads
    execute_script("window.heldUploads.forEach((upload) => upload())")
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
    click_button "Report a problem"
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

  # SCREENSHOTS=dir keeps a picture of the page, tall enough for the form.
  def screenshot(name)
    return if ENV["SCREENSHOTS"].blank?

    window = page.driver.browser.manage.window
    size = window.size
    window.resize_to(size.width, 1900)
    execute_script("window.scrollTo({ top: 0, behavior: 'instant' })")
    page.save_screenshot(File.join(ENV["SCREENSHOTS"], "600-#{name}.png"))
    window.resize_to(size.width, size.height)
  end
end
