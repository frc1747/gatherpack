require "test_helper"

class StaticHeadersTest < ActionDispatch::IntegrationTest
  # Collects what an environment file assigns, so production's settings can be
  # read without booting production.
  class RecordedConfig < ActiveSupport::OrderedOptions
    def [](key)
      key?(key.to_sym) ? super : (self[key] = RecordedConfig.new)
    end
  end

  SECURITY_HEADERS = {
    "X-Content-Type-Options" => "nosniff",
    "X-Frame-Options" => "SAMEORIGIN",
    "Cross-Origin-Resource-Policy" => "same-origin"
  }.freeze

  %w[/assets/application-0123abcd.js /offline.html].each do |path|
    test "production serves #{path} with the security headers" do
      status, headers = get_static(path)

      assert_equal 200, status
      SECURITY_HEADERS.each { |name, value| assert_equal value, headers[name], name }
      assert_equal page_permissions_policy, headers["Permissions-Policy"]
    end

    # The file server has never sent one in production; adding it here would
    # also cache files that keep their names, such as the offline page.
    test "production adds no Cache-Control to #{path}" do
      _status, headers = get_static(path)

      assert_nil headers["Cache-Control"]
    end
  end

  test "the header names added for production's static files are lowercase" do
    names = production_static_headers.keys

    assert_not_empty names
    names.each { |name| assert_equal name.downcase, name }
  end

  test "the running app's public files send the permissions policy and keep their cache header" do
    get "/robots.txt"

    assert_response :success
    assert_equal page_permissions_policy, response.headers["Permissions-Policy"]
    assert_equal "public, max-age=#{1.hour.to_i}", response.headers["Cache-Control"]
  end

  private

  def page_permissions_policy
    Rails.application.config.action_dispatch.default_headers.fetch("Permissions-Policy")
  end

  def get_static(path)
    Dir.mktmpdir do |root|
      file = File.join(root, path)
      FileUtils.mkdir_p(File.dirname(file))
      File.write(file, "ok")

      static = ActionDispatch::Static.new(->(_env) { [ 404, {}, [] ] }, root, headers: production_static_headers)
      status, headers, body = static.call(Rack::MockRequest.env_for(path))
      body.close if body.respond_to?(:close)
      [ status, Rack::Headers[headers] ]
    end
  end

  # As a production boot builds them: the environment file, then the initializer.
  def production_static_headers
    server = Rails.application.config.public_file_server
    original = server.headers
    server.headers = production_config.public_file_server.headers.presence
    load Rails.root.join("config/initializers/permissions_policy.rb").to_s
    server.headers
  ensure
    server.headers = original
  end

  def production_config
    config = RecordedConfig.new
    recorder = Object.new
    recorder.define_singleton_method(:config) { config }
    Rails.application.define_singleton_method(:configure) { |&block| recorder.instance_eval(&block) }
    load Rails.root.join("config/environments/production.rb").to_s
    config
  ensure
    Rails.application.singleton_class.remove_method(:configure)
  end
end
