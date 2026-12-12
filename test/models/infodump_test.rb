require "test_helper"

class InfodumpTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @path = Rails.root.join("tmp", "settings-infodump-test-#{Process.pid}.pstore").to_s
    File.delete(@path) if File.exist?(@path)
    @original_store = Settings.instance.store
    Settings.instance.store = PStore.new(@path, true)
    Settings[:title] = "Example Club"

    @alice = people(:one)
    @items = []
    Announcement.delete_all

    # Only this test's sections: features in the build register their own.
    @registered = GatherPack::Digests.instance_variable_get(:@entries).dup
    @to_do_sources = GatherPack::Digests.instance_variable_get(:@to_do_sources).dup
    GatherPack::Digests.instance_variable_get(:@entries).clear
    GatherPack::Digests.instance_variable_get(:@to_do_sources).clear
    items = @items
    GatherPack::Digests.register_to_do(:test_forms, label: "Forms", order: 10, build: ->(_reader) { items })
  end

  teardown do
    GatherPack::Digests.instance_variable_set(:@entries, @registered)
    GatherPack::Digests.instance_variable_set(:@to_do_sources, @to_do_sources)
    Settings.instance.store = @original_store
    File.delete(@path) if File.exist?(@path)
  end

  def announce
    Announcement.create!(title: "Kickoff", content: "See you there", start_time: 1.day.ago, end_time: 1.day.from_now)
  end

  def owe_form
    @items << GatherPack::Digests::ToDo.new(person: @alice, kind: "Forms", text: "Club rules", due: nil, link: nil)
  end

  def sent
    infodump = Infodump.new(@alice)
    infodump.generate
    infodump.send
    enqueued_jobs.select { |job| job[:job] == SendEmailJob }.map { |job| ActiveJob::Arguments.deserialize(job[:args]) }
  end

  test "only announcements keep the Announcements subject" do
    Settings[:feature_digests] = "true"
    announce

    _gateway, _address, subject, body = sent.sole
    assert_equal "Your Example Club Announcements", subject
    assert_not_includes body, "To do"
  end

  test "To do switches the subject to the Weekly Infodump" do
    Settings[:feature_digests] = "true"
    announce
    owe_form

    _gateway, _address, subject, body = sent.sole
    assert_equal "Your Example Club Weekly Infodump", subject
    assert_includes body, "Kickoff"
    assert_includes body, "<h2>To do</h2><h3>You</h3><h4>Forms</h4><ul><li>Club rules, no deadline</li></ul>"
  end

  test "goes out when To do is all there is" do
    Settings[:feature_digests] = "true"
    owe_form

    _gateway, address, subject, _body = sent.sole
    assert_equal @alice.user.email, address
    assert_equal "Your Example Club Weekly Infodump", subject
  end

  test "nothing at all sends nothing" do
    Settings[:feature_digests] = "true"

    assert_empty sent
  end

  test "To do waits for summaries to be on" do
    owe_form

    assert_empty sent
  end
end
