require "application_system_test_case"

# Widget JavaScript under an enforced Content Security Policy: no
# 'unsafe-eval', and inline scripts only with the page's nonce.
class WidgetsTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers

  # Writes a line into root, counts its runs and cleanups per widget, and
  # keeps widget.refresh where the test can call it.
  CODE = <<~JS
    const line = document.createElement("p")
    line.className = "widget-ran"
    line.textContent = "Ran " + widget.title
    root.append(line)
    const log = window.widgetLog ||= {}
    const entry = log[widget.id] ||= { runs: 0, cleanups: 0 }
    entry.runs += 1
    entry.refresh = widget.refresh
    return () => { entry.cleanups += 1 }
  JS

  setup do
    # config.hosts allows localhost, not Capybara's default 127.0.0.1.
    @always_include_port = Capybara.always_include_port
    Capybara.app_host = "http://localhost"
    Capybara.always_include_port = true

    @path = Rails.root.join("tmp", "widgets-system-test-#{Process.pid}.pstore").to_s
    File.delete(@path) if File.exist?(@path)
    @original_store = Settings.instance.store
    Settings.instance.store = PStore.new(@path, true)
    Settings[:feature_widgets] = "true"
    # Where the csp_enforce setting exists, it picks report-only for each
    # request, over the env this test sets.
    Settings[:csp_enforce] = "true" if Settings.get(:csp_enforce)

    enforce_content_security_policy

    @user = User.create!(email: "admin@example.com", password: "Password1!", admin: true)
    Person.create!(user: @user, first_name: "Nadia", last_name: "Northwind")
    sign_in @user
    # Start with an empty console: the log carries over between tests.
    page.driver.browser.logs.get(:browser)

    @scoped = Widget.create!(title: "Scoped", content: "Scoped body", javascript: CODE, placement: "left")
    @shadow = Widget.create!(title: "Shadow", content: "Shadow body", javascript: CODE, style_mode: "replace", placement: "right")
  end

  teardown do
    @original_env_config&.each { |key, value| Rails.application.env_config[key] = value }
    Settings.instance.store = @original_store
    File.delete(@path) if File.exist?(@path)
    Capybara.app_host = nil
    Capybara.always_include_port = @always_include_port
  end

  test "the policy is enforced" do
    # Asked from the page's own code: scripts the test driver runs may eval.
    probe = Widget.create!(title: "Probe", placement: "top", javascript: <<~JS)
      const line = document.createElement("p")
      line.className = "widget-ran"
      try { line.textContent = "new Function ran " + new Function("return 1")() } catch (error) { line.textContent = error.name }
      root.append(line)
    JS

    visit root_path
    execute_script(<<~JS)
      const script = document.createElement("script")
      script.textContent = "window.inlineRan = true"
      document.head.append(script)
    JS
    assert_not evaluate_script("window.inlineRan === true")
    assert_selector "[data-widget='#{probe.neat_id}'] .widget-ran", text: "EvalError"
  end

  test "widget code runs on a full page load in scoped and replace mode" do
    visit root_path

    assert_selector "[data-widget='#{@scoped.neat_id}'] .widget-ran", text: "Ran Scoped"
    assert_equal "Ran Shadow", shadow_text(@shadow)
    assert_equal 1, runs(@scoped)
    assert_equal 1, runs(@shadow)
    assert_no_widget_errors
  end

  test "widget code runs when the frame reloads, after cleaning up the old run" do
    visit root_path
    assert_selector "[data-widget='#{@scoped.neat_id}'] .widget-ran"
    wait_for { runs(@shadow) == 1 }

    [ @scoped, @shadow ].each { |widget| execute_script("window.widgetLog[#{widget.neat_id.to_json}].refresh()") }

    wait_for { runs(@scoped) == 2 && runs(@shadow) == 2 }
    assert_equal 1, cleanups(@scoped)
    assert_equal 1, cleanups(@shadow)
    assert_selector "[data-widget='#{@scoped.neat_id}'] .widget-ran", count: 1
    assert_equal "Ran Shadow", shadow_text(@shadow)
    assert_no_widget_errors
  end

  test "a widget's reload after an edit runs the new code" do
    visit root_path
    assert_selector "[data-widget='#{@scoped.neat_id}'] .widget-ran", text: "Ran Scoped"

    @scoped.update!(javascript: CODE.sub('"Ran "', '"Edited "'))
    execute_script("window.widgetLog[#{@scoped.neat_id.to_json}].refresh()")

    assert_selector "[data-widget='#{@scoped.neat_id}'] .widget-ran", text: "Edited Scoped"
    assert_equal 1, cleanups(@scoped)
    assert_no_widget_errors
  end

  test "widget code cleans up on leaving the page and runs again on coming back" do
    visit root_path
    assert_selector "[data-widget='#{@scoped.neat_id}'] .widget-ran"
    wait_for { runs(@shadow) == 1 }

    execute_script("Turbo.visit(#{settings_path.to_json})")
    assert_current_path settings_path
    wait_for { cleanups(@scoped) == 1 && cleanups(@shadow) == 1 }

    # Turbo first shows its cached copy of Home, which runs the widgets too;
    # wait for the frames the server sends this time.
    execute_script(<<~JS)
      window.framesLoaded = 0
      document.addEventListener("turbo:frame-load", () => window.framesLoaded += 1)
      Turbo.visit(#{root_path.to_json})
    JS
    wait_for { evaluate_script("window.framesLoaded") == 2 }

    assert evaluate_script("window.widgetLog !== undefined"), "Turbo should have rendered Home without a full page load"
    [ @scoped, @shadow ].each { |widget| wait_for { runs(widget) - cleanups(widget) == 1 } }
    assert_selector "[data-widget='#{@scoped.neat_id}'] .widget-ran", count: 1
    assert_equal "Ran Shadow", shadow_text(@shadow)
    assert_no_widget_errors
  end

  test "code with a closing script tag or a comment opener behaves as written" do
    tricky = Widget.create!(title: "Tricky", placement: "top", javascript: <<~'JS')
      const text = "</script><b class='broke-out'>out</b><!-- <script>"
      const line = document.createElement("p")
      line.className = "widget-ran"
      line.textContent = [ text.length, `</SCRIPT>`.length, String.raw`</script>`, /<!--/u.test("a<!--b") ].join(" ")
      root.append(line)
    JS

    visit root_path

    assert_selector "[data-widget='#{tricky.neat_id}'] .widget-ran", text: "50 9 </script> true"
    assert_no_selector ".broke-out"
    assert_selector "[data-widget='#{@scoped.neat_id}'] .widget-ran"
    assert_no_widget_errors
  end

  test "HTML that names the widget controller can't make it run code" do
    visit root_path
    assert_selector "[data-widget='#{@scoped.neat_id}'] .widget-ran"

    execute_script(<<~JS)
      document.body.insertAdjacentHTML("beforeend", `
        <div data-controller="widget" data-widget-id-value="wdg_fake" data-widget-version-value="1"
          data-widget-code-value="window.pwned = 1">Fake</div>
        <div data-controller="widget" data-widget-id-value="#{@scoped.neat_id}" data-widget-version-value="1"
          data-widget-code-value="window.pwned = 2">Copy</div>`)
    JS

    # Done when the attribute's code ran, or the fake widget gave up.
    messages = []
    wait_for do
      messages += page.driver.browser.logs.get(:browser).map(&:message)
      evaluate_script("window.pwned") || messages.any? { |m| m.include?("(wdg_fake) failed:") }
    end
    assert_nil evaluate_script("window.pwned")
    assert_empty messages.grep(/Content Security Policy/)
  end

  test "a widget that goes away while its code loads logs nothing" do
    visit root_path
    assert_selector "[data-widget='#{@scoped.neat_id}'] .widget-ran"

    execute_script(<<~JS)
      document.body.insertAdjacentHTML("beforeend", `
        <div id="gone" data-controller="widget" data-widget-id-value="wdg_gone" data-widget-version-value="1"></div>
        <div data-controller="widget" data-widget-id-value="wdg_stays" data-widget-version-value="1"></div>`)
      queueMicrotask(() => document.getElementById("gone").remove())
    JS

    # The one still on the page reports its failed load; the one removed
    # mid-load (its load failed the same way) says nothing.
    messages = []
    wait_for do
      messages += page.driver.browser.logs.get(:browser).map(&:message)
      messages.any? { |m| m.include?("(wdg_stays) failed:") } &&
        evaluate_script("performance.getEntriesByType('resource').some(e => e.name.includes('/widgets/wdg_gone/code.js'))")
    end
    sleep 0.3
    messages += page.driver.browser.logs.get(:browser).map(&:message)
    assert_empty messages.grep(/\(wdg_gone\) failed/)
  end

  test "in scoped mode root holds only the widget's content" do
    plain = Widget.create!(title: "Plain", placement: "top", content: "Hello", javascript: <<~JS)
      const line = document.createElement("p")
      line.className = "widget-ran"
      line.textContent = root.firstElementChild.tagName + " " + root.textContent.includes("widget-ran")
      root.append(line)
    JS

    visit root_path

    assert_selector "[data-widget='#{plain.neat_id}'] .widget-ran", text: "P false"
    assert_no_widget_errors
  end

  test "Markdown content can't supply code for a widget to run" do
    content = <<~HTML
      <p data-widget-target="code">window.pwned = (window.pwned || 0) + 1</p>
      <div data-widget-code-value="window.pwned = (window.pwned || 0) + 10">Hi</div>
    HTML
    markdown_only = Widget.create!(title: "Markdown only", placement: "top", content: content)
    with_code = Widget.create!(title: "With code", placement: "top", content: content, javascript: CODE)

    visit root_path

    assert_selector "[data-widget='#{markdown_only.neat_id}']", text: "Hi"
    assert_selector "[data-widget='#{with_code.neat_id}'] .widget-ran", text: "Ran With code"
    assert_selector "[data-widget='#{@scoped.neat_id}'] .widget-ran"
    assert_nil evaluate_script("window.pwned")
  end

  test "code that doesn't parse is logged with the widget's title and id, and the others still run" do
    broken = Widget.create!(title: "Broken", placement: "top", javascript: "this is not code(")

    visit root_path

    assert_selector "[data-widget='#{@scoped.neat_id}'] .widget-ran"
    messages = []
    wait_for { (messages += page.driver.browser.logs.get(:browser).map(&:message)).any? { |m| m.include?(%(Widget \\"Broken\\" (#{broken.neat_id}) failed:)) } }
    assert messages.any? { |m| m.include?("(#{broken.neat_id}) failed:") && m.include?("SyntaxError") }, "The syntax error is what gets logged"
    assert_empty messages.grep(/Content Security Policy/)
  end

  private

  # This branch ships no policy, so swap in one like the one the app enforces:
  # scripts from this host (and the CDN the layout uses), inline scripts only
  # with the response's nonce, and no eval.
  def enforce_content_security_policy
    policy = ActionDispatch::ContentSecurityPolicy.new do |p|
      p.default_src :self
      p.object_src :none
      p.script_src :self, "https://cdnjs.cloudflare.com"
      p.style_src :self, :unsafe_inline, "https://fonts.googleapis.com"
      p.font_src :self, :data, "https://fonts.gstatic.com"
      p.img_src :self, :https, :data, :blob
    end
    settings = {
      "action_dispatch.content_security_policy" => policy,
      "action_dispatch.content_security_policy_report_only" => false,
      "action_dispatch.content_security_policy_nonce_generator" => ->(_request) { SecureRandom.base64(16) },
      "action_dispatch.content_security_policy_nonce_directives" => %w[script-src]
    }
    @original_env_config = Rails.application.env_config.slice(*settings.keys)
    Rails.application.env_config.merge!(settings)
  end

  def runs(widget)
    evaluate_script("window.widgetLog?.[#{widget.neat_id.to_json}]?.runs ?? 0")
  end

  def cleanups(widget)
    evaluate_script("window.widgetLog?.[#{widget.neat_id.to_json}]?.cleanups ?? 0")
  end

  def shadow_text(widget)
    wait_for { evaluate_script("document.querySelector('[data-widget=\"#{widget.neat_id}\"]')?.shadowRoot?.querySelector('.widget-ran') != null") }
    evaluate_script("document.querySelector('[data-widget=\"#{widget.neat_id}\"]').shadowRoot.querySelector('.widget-ran').textContent")
  end

  def wait_for(timeout: Capybara.default_max_wait_time)
    deadline = Time.current + timeout
    until yield
      flunk "Timed out waiting for the widget" if Time.current > deadline
      sleep 0.05
    end
  end

  # No CSP violations and no widget errors in the browser console.
  def assert_no_widget_errors
    messages = page.driver.browser.logs.get(:browser).map(&:message)
    assert_empty messages.grep(/Content Security Policy|Widget \\?"/)
  end
end
