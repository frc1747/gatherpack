require "test_helper"

class NullByteParamsTest < ActiveSupport::TestCase
  setup do
    @seen = nil
    @middleware = NullByteParams.new(->(env) { @seen = env; [ 200, {}, [] ] })
  end

  test "the query string and a form body lose their NUL bytes" do
    env = form_env("/people?q[name]=a%00b", "user[email]=a%00b%40example.com")

    @middleware.call(env)

    assert_equal "ab", Rack::Request.new(@seen).GET.dig("q", "name")
    assert_equal "ab@example.com", Rack::Request.new(@seen).POST.dig("user", "email")
    assert_equal "ab@example.com", ActionDispatch::Request.new(@seen).POST.dig("user", "email")
  end

  test "a value with a bad encoding doesn't stop the rest being stripped" do
    env = form_env("/users/sign_in", "junk=%FF%00&user[email]=a%00b%40example.com")

    @middleware.call(env)

    form = Rack::Request.new(@seen).POST
    assert_equal "ab@example.com", form.dig("user", "email")
    assert_equal "\xFF".b, form["junk"].b
  end

  test "a JSON body is left unread" do
    env = Rack::MockRequest.env_for("/gateways/x/webhook", method: "POST", input: %({"a":"b\\u0000c"}), "CONTENT_TYPE" => "application/json")

    @middleware.call(env)

    assert_nil @seen["RAW_POST_DATA"]
    assert_nil @seen["action_dispatch.request.request_parameters"]
    assert_equal 0, @seen["rack.input"].pos
  end

  test "a form body with no length is left unread" do
    env = form_env("/users/sign_in", "user[email]=a%00b")
    env.delete("CONTENT_LENGTH")
    env["HTTP_TRANSFER_ENCODING"] = "chunked"

    @middleware.call(env)

    assert_nil @seen["rack.request.form_hash"]
    assert_equal 0, @seen["rack.input"].pos
  end

  test "inbound email is left alone" do
    env = form_env("/rails/action_mailbox/postmark/inbound_emails?x=a%00b", "RawEmail=a%00b")

    @middleware.call(env)

    assert_nil @seen["rack.request.form_hash"]
    assert_nil @seen["rack.request.query_hash"]
    assert_nil @seen["action_dispatch.request.query_parameters"]
  end

  private

  def form_env(path, body)
    Rack::MockRequest.env_for(path, method: "POST", input: body, "CONTENT_TYPE" => "application/x-www-form-urlencoded")
  end
end
