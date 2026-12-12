require "test_helper"

class MailboxMessageSandboxTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  # Tries to run script, redirect the page and close the frame's attributes.
  BODY = <<~HTML
    <meta http-equiv="refresh" content="0;url=https://evil.example/">
    <script>window.fromEmail = 1</script>
    "></iframe><script>window.fromEmail = 2</script>
    <meta http-equiv="refresh" content="0;url=https://evil.example/">
  HTML

  setup do
    host! "localhost"

    @admin = User.create!(email: "admin@example.com", password: "Password1!", admin: true)
    Person.create!(user: @admin, first_name: "Test", last_name: "Person")
    @mailbox = Mailbox.create!(address: "team")
    @message = MailboxMessage.create!(mailbox: @mailbox, from: "sender@example.com", subject: "Hello", body: BODY)
  end

  test "the email body is only rendered inside a frame that can't run scripts" do
    sign_in @admin

    get mailbox_mailbox_message_path(@mailbox, @message)

    assert_response :success
    page = Nokogiri::HTML5(response.body)

    frames = page.css("iframe")
    assert_equal 1, frames.size
    frame = frames.first
    assert frame.key?("sandbox"), "the message frame isn't sandboxed"
    assert_not_includes frame["sandbox"].downcase.split, "allow-scripts"
    assert_equal BODY, frame["srcdoc"].gsub("\r\n", "\n")

    # The frame's content is an attribute value, so none of it is part of the
    # page itself.
    assert_empty page.css("meta[http-equiv]").select { |meta| meta["http-equiv"].casecmp?("refresh") }
    assert_empty page.css("script").select { |script| script.text.include?("fromEmail") }
  end
end
