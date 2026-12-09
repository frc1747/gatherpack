require "test_helper"

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  # A test's sign_in is used up by the next request the app sees. Only a page
  # visit may use it: a browser's own fetches (manifest, service worker) and a
  # late request from the previous test's page would otherwise take it. The
  # header is absent on origins a browser doesn't trust, so those still count.
  module PageVisitsTakeTheSignIn
    def asset_request?
      super || (env.key?("HTTP_SEC_FETCH_MODE") && env["HTTP_SEC_FETCH_MODE"] != "navigate")
    end
  end
  Warden::Proxy.prepend(PageVisitsTakeTheSignIn)

  # A late response from the previous test can put its session cookie back after
  # Capybara clears it, and Devise then signs the new user out if that session
  # looks idle, as it does after a test that travelled in time. A sign_in starts
  # from a fresh session, as a new browser would. Warden only queues sign_ins
  # once a test has loaded its test helpers.
  Warden::Manager.on_request({}, :unshift) do |proxy|
    next unless Warden.respond_to?(:_on_next_request)

    proxy.raw_session.clear if Warden._on_next_request.any? && !proxy.asset_request?
  end

  # Capybara 3.40 ends a session reset by clearing site data for every origin
  # with Storage.clearDataForOrigin(origin: "*"), which Chrome 158 rejects with
  # "* is not a valid URL". Clear the origin the app is served from instead, and
  # all cookies as before. Remove when Capybara fixes this:
  # https://github.com/teamcapybara/capybara/blob/3.40.0/lib/capybara/selenium/driver_specializations/chrome_driver.rb
  module ClearStorageWithoutWildcardOrigin
    private

    def execute_cdp(command, params = {})
      return super unless command == "Storage.clearDataForOrigin" && params[:origin] == "*"

      super("Network.clearBrowserCookies")
      uri = URI(Capybara.app_host || Capybara.current_session.server_url)
      super(command, **params, origin: "#{uri.scheme}://#{uri.host}:#{uri.port}")
    end
  end
  Capybara::Selenium::Driver::ChromeDriver.prepend(ClearStorageWithoutWildcardOrigin)

  # The browser is shared between tests, and some of them resize it.
  setup { page.current_window.resize_to(1400, 1400) }

  # A service worker outlives the test that installed it, and handles the next
  # test's asset requests while it updates or removes itself.
  teardown do
    if page.current_url.start_with?("http")
      page.evaluate_async_script(<<~JS)
        const done = arguments[0]
        if (!navigator.serviceWorker) return done()
        navigator.serviceWorker.getRegistrations().then((registrations) => Promise.all(registrations.map((r) => r.unregister()))).finally(done)
      JS
    end
  rescue Selenium::WebDriver::Error::WebDriverError, Capybara::CapybaraError
    nil # The page is mid-dialog or gone, which the session reset handles.
  end

  # When a browser test ends in an error (a page load that never finishes
  # surfaces as Net::ReadTimeout), record which requests the test server is
  # still answering and where every thread is, next to the failure screenshot
  # that CI keeps. Runs before the teardown above, which can stall too.
  teardown do
    next unless failures.any? { |failure| failure.is_a?(Minitest::UnexpectedError) }

    dir = Rails.root.join("tmp/screenshots")
    FileUtils.mkdir_p(dir)
    File.open(dir.join("diagnostics_#{method_name.parameterize(separator: "_")}.txt"), "w") do |file|
      file.puts "Requests the test server is still answering: #{Capybara.current_session.server&.send(:middleware)&.pending_requests.inspect}"
      Thread.list.each do |thread|
        file.puts "", "#{thread.inspect} (#{thread.status})"
        Array(thread.backtrace).first(60).each { |line| file.puts "  #{line}" }
      end
    end
  end

  if ENV["CAPYBARA_SERVER_PORT"]
    served_by host: "rails-app", port: ENV["CAPYBARA_SERVER_PORT"]

    driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ], options: {
      browser: :remote,
      url: "http://#{ENV["SELENIUM_HOST"]}:4444"
    }
  else
    driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ]
  end
end
