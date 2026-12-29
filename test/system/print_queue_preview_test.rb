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
      { "Broken" => three_mf("not xml"), "Endless" => three_mf(model_xml(deep, [ [ 12 ] ])), "Empty" => binary_stl(0, 0, 0) }.each do |name, bytes|
        upload = model_upload(bytes, name == "Empty" ? "empty.stl" : "#{name}.3mf")
        PrintQueue::Actions.add_part(print_request, { name: name }, by: @world.requester, upload: upload)
      end
      visit_as @world.requester, print_queue_request_path(print_request), PHONE
      %w[Broken Endless Empty].each do |name|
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

  def library_requests
    evaluate_script("performance.getEntriesByType('resource').map((entry) => entry.name).filter((name) => /\\/three-/.test(name))")
  end

  # How many colors are in the canvas's picture, seen through a screenshot of
  # it: what's drawn isn't kept for script to read.
  def colors_drawn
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
        done(new Set(pixels).size)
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
  # or with the page's nonce; no eval, no workers from data or blobs.
  def with_enforced_policy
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
