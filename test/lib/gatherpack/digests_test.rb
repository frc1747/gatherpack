require "test_helper"

class GatherPack::DigestsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    # Only this test's sections and to-do sources, set aside before it
    # registers its own: features in the build register theirs.
    @registered = GatherPack::Digests.instance_variable_get(:@entries).dup
    @to_do_sources = GatherPack::Digests.instance_variable_get(:@to_do_sources).dup
    GatherPack::Digests.instance_variable_get(:@to_do_sources).clear
    GatherPack::Digests.unregister(:to_do)

    @path = Rails.root.join("tmp", "settings-digests-test-#{Process.pid}.pstore").to_s
    File.delete(@path) if File.exist?(@path)
    @original_store = Settings.instance.store
    Settings.instance.store = PStore.new(@path, true)
    Settings[:time_zone] = "America/Chicago"
    Settings[:title] = "Example Club"

    @alice = people(:one)
    @bob = people(:two)
    @calls = []
    @delivery = { test_tasks: :daily, test_news: :weekly }
    calls = @calls
    delivery = @delivery
    alice = @alice

    GatherPack::Digests.register(:test_tasks, label: "Tasks", delivery: -> { delivery[:test_tasks] },
      build: ->(person, since:) {
        calls << [ :test_tasks, person, since ]
        next unless person == alice

        GatherPack::Digests::Section.new(body: "<p>Two tasks for <b>#{ERB::Util.h("A & B")}</b></p>", link: "https://example.com/tasks?a=1&b=2")
      })
    GatherPack::Digests.register(:test_news, label: "News", delivery: -> { delivery[:test_news] },
      build: ->(person, since:) {
        calls << [ :test_news, person, since ]
        next unless person == alice

        GatherPack::Digests::Section.new(heading: "Club <news>", body: "<p>Something new</p>")
      })

    Announcement.delete_all
  end

  teardown do
    GatherPack::Digests.unregister(:test_tasks)
    GatherPack::Digests.unregister(:test_news)
    GatherPack::Digests.unregister(:test_site)
    GatherPack::Digests.unregister(:badges)
    GatherPack::Digests.instance_variable_set(:@entries, @registered)
    GatherPack::Digests.instance_variable_set(:@to_do_sources, @to_do_sources)
    Settings.instance.store = @original_store
    File.delete(@path) if File.exist?(@path)
  end

  def turn_on
    Settings[:feature_digests] = "true"
  end

  # 13:30 UTC is 7:30 in Chicago, after the default 7:00.
  def morning
    Time.utc(2026, 11, 17, 13, 30)
  end

  def choose(person, key, delivery)
    NoticePreference.create!(person: person, key: key.to_s, delivery: delivery.to_s)
  end

  def infodump_body(person)
    infodump = Infodump.new(person)
    infodump.generate
    infodump.send
    sent_emails.last&.last
  end

  def ward(first_name, last_name = "Carter")
    Person.create!(first_name: first_name, last_name: last_name, display_name: "#{first_name} #{last_name}")
  end

  # person.wards comes from guardianships where those are merged; here the
  # reader is given their wards directly.
  def give_wards(reader, *wards)
    reader.define_singleton_method(:wards) { Person.where(id: wards.map(&:id)) }
  end

  def to_do(person, text, kind: "Forms", due: nil, link: nil)
    GatherPack::Digests::ToDo.new(person: person, kind: kind, text: text, due: due, link: link)
  end

  # Registers a to-do source that hands every reader the given items.
  def to_do_source(key, items, label: "Forms", order: 10)
    GatherPack::Digests.register_to_do(key, label: label, order: order, build: ->(_reader) { items })
  end

  def sent_emails
    enqueued_jobs.select { |job| job[:job] == SendEmailJob }.map { |job| ActiveJob::Arguments.deserialize(job[:args]) }
  end

  test "takes each section's delivery from the feature and treats anything unknown as off" do
    assert_equal :weekly, GatherPack::Digests[:test_news].delivery

    @delivery[:test_news] = "both"
    assert_equal :both, GatherPack::Digests[:test_news].delivery

    @delivery[:test_news] = :hourly
    assert_equal :off, GatherPack::Digests[:test_news].delivery

    @delivery[:test_news] = nil
    assert_equal :off, GatherPack::Digests[:test_news].delivery
  end

  test "handles a section only while summaries are on" do
    assert_not GatherPack::Digests.handles?(:test_tasks)

    turn_on
    assert GatherPack::Digests.handles?(:test_tasks)
    assert_not GatherPack::Digests.handles?(:test_unknown)

    @delivery[:test_tasks] = :off
    assert GatherPack::Digests.handles?(:test_tasks)
  end

  test "daily combines every daily section into one email per person" do
    turn_on
    @delivery[:test_news] = :daily

    DeliverDailyDigestsJob.perform_now(morning)

    emails = sent_emails
    assert_equal 1, emails.size
    _gateway, address, subject, body = emails.first
    assert_equal @alice.user.email, address
    assert_equal "Your Example Club update", subject
    assert_includes body, "<h1>November 17 Update for Alice Anderson</h1>"
    assert_includes body, "<h2>Tasks</h2><p>Two tasks for <b>A &amp; B</b></p>"
    assert_includes body, "<a href=\"https://example.com/tasks?a=1&amp;b=2\">Open Tasks</a>"
    assert_includes body, "<h2>Club &lt;news&gt;</h2><p>Something new</p>"

    since = Time.utc(2026, 11, 16, 13, 0)
    assert(@calls.all? { |_key, _person, given| given == since })
  end

  test "a person with nothing gets no email but is not asked again that day" do
    turn_on

    DeliverDailyDigestsJob.perform_now(morning)

    assert_equal [ @alice.user.email ], sent_emails.map(&:second)
    assert_not DigestDelivery.find_by(person: @bob).sent
    assert DigestDelivery.find_by(person: @alice).sent
  end

  test "daily sends at most once per person per day" do
    turn_on

    DeliverDailyDigestsJob.perform_now(morning)
    DeliverDailyDigestsJob.perform_now(morning + 15.minutes)

    assert_equal 1, sent_emails.size
    assert_equal 1, @calls.count { |key, person, _| key == :test_tasks && person == @alice }

    DeliverDailyDigestsJob.perform_now(morning + 1.day)
    assert_equal 2, sent_emails.size
  end

  test "daily waits for 7:00 in the site's time zone" do
    turn_on

    DeliverDailyDigestsJob.perform_now(morning - 45.minutes)
    assert_empty sent_emails

    DeliverDailyDigestsJob.perform_now(morning)
    assert_equal 1, sent_emails.size
  end

  test "daily goes out at 7:00 local time on the day the clocks change" do
    turn_on

    DeliverDailyDigestsJob.perform_now(Time.utc(2026, 11, 1, 12, 59))
    assert_empty sent_emails

    DeliverDailyDigestsJob.perform_now(Time.utc(2026, 11, 1, 13, 0))
    assert_equal 1, sent_emails.size
  end

  test "daily leaves out weekly and off sections" do
    turn_on
    @delivery[:test_tasks] = :off

    DeliverDailyDigestsJob.perform_now(morning)

    assert_empty sent_emails
    assert_empty @calls
  end

  test "daily skips a section that raises and sends the rest" do
    turn_on
    @delivery[:test_news] = :daily
    GatherPack::Digests.register(:test_tasks, label: "Tasks", delivery: -> { :daily }, build: ->(*) { raise "broken" })

    DeliverDailyDigestsJob.perform_now(morning)

    body = sent_emails.first.last
    assert_includes body, "Something new"
    assert_not_includes body, "Tasks"
  end

  test "weekly sections make the Infodump go out with no announcements" do
    turn_on

    infodump = Infodump.new(@alice)
    infodump.generate
    assert_enqueued_with(job: SendEmailJob) { infodump.send }

    body = sent_emails.first.last
    assert_includes body, "<h2>Club &lt;news&gt;</h2><p>Something new</p>"
    assert_not_includes body, "Two tasks"
    assert(@calls.all? { |_key, _person, since| since.between?(8.days.ago, 6.days.ago) })
  end

  test "the Infodump stays quiet for a person with nothing" do
    turn_on

    infodump = Infodump.new(@bob)
    infodump.generate
    assert_no_enqueued_jobs(only: SendEmailJob) { infodump.send }
  end

  test "both sends a section daily and in the Infodump" do
    turn_on
    @delivery[:test_tasks] = :both

    DeliverDailyDigestsJob.perform_now(morning)
    infodump = Infodump.new(@alice)
    infodump.generate
    infodump.send

    daily, weekly = sent_emails.map(&:last)
    assert_includes daily, "Two tasks"
    assert_includes weekly, "Two tasks"
    assert_includes weekly, "Something new"
  end

  test "off leaves a section out of the Infodump" do
    turn_on
    @delivery[:test_news] = :off

    infodump = Infodump.new(@alice)
    infodump.generate
    assert_no_enqueued_jobs(only: SendEmailJob) { infodump.send }
  end

  test "with the flag off nothing is sent or added" do
    DeliverDailyDigestsJob.perform_now(morning)
    infodump = Infodump.new(@alice)
    infodump.generate
    infodump.send

    assert_empty sent_emails
    assert_empty @calls
    assert_equal 0, DigestDelivery.count
  end

  test "old delivery records are pruned" do
    turn_on
    old = DigestDelivery.create!(person: @bob, delivered_on: Date.new(2026, 8, 1))

    DeliverDailyDigestsJob.perform_now(morning)

    assert_not DigestDelivery.exists?(old.id)
  end

  test "each is a site choice that leaves a section out of both summaries" do
    turn_on
    @delivery[:test_tasks] = :each
    @delivery[:test_news] = :each
    assert_equal :each, GatherPack::Digests[:test_tasks].delivery

    DeliverDailyDigestsJob.perform_now(morning)
    infodump = Infodump.new(@alice)
    infodump.generate
    infodump.send

    assert_empty sent_emails
    assert_empty @calls
  end

  test "delivery_for takes the person's own choice only while summaries are on" do
    choose(@alice, :test_tasks, :each)

    assert_equal :daily, GatherPack::Digests.delivery_for(:test_tasks, @alice)

    turn_on
    assert_equal :each, GatherPack::Digests.delivery_for(:test_tasks, @alice)
    assert_equal :daily, GatherPack::Digests.delivery_for(:test_tasks, @bob)
    assert_equal :weekly, GatherPack::Digests.delivery_for(:test_news, @alice)
  end

  test "delivery_for keeps the site's choice for a section people can't choose" do
    turn_on
    GatherPack::Digests.register(:test_site, label: "Site only", delivery: -> { :weekly }, build: ->(*) { }, personal: false)
    choose(@alice, :test_site, :each)

    assert_equal :weekly, GatherPack::Digests.delivery_for(:test_site, @alice)
    assert_not_includes GatherPack::Digests.personal_entries.map(&:key), :test_site
  end

  test "delivery_for is off for a section nobody registered" do
    turn_on

    assert_equal :off, GatherPack::Digests.delivery_for(:test_unknown, @alice)
  end

  test "sections registered without personal: are personal" do
    assert GatherPack::Digests[:test_tasks].personal
  end

  test "daily and weekly pick each person's sections by their own choice" do
    turn_on
    choose(@alice, :test_tasks, :weekly)
    choose(@alice, :test_news, :daily)

    DeliverDailyDigestsJob.perform_now(morning)
    daily = sent_emails.last.last
    assert_includes daily, "Something new"
    assert_not_includes daily, "Two tasks"

    weekly = infodump_body(@alice)
    assert_includes weekly, "Two tasks"
    assert_not_includes weekly, "Something new"
  end

  test "a person who chose each or off gets the section in neither summary" do
    turn_on
    choose(@alice, :test_tasks, :each)
    choose(@alice, :test_news, :off)

    DeliverDailyDigestsJob.perform_now(morning)
    infodump = Infodump.new(@alice)
    infodump.generate
    infodump.send

    assert_empty sent_emails
  end

  test "a person's daily choice sends the daily email when the site sends nothing daily" do
    turn_on
    @delivery[:test_tasks] = :weekly
    # Only this test's sections: features in the build register their own.
    registered = GatherPack::Digests.instance_variable_get(:@entries).dup
    (GatherPack::Digests.entries.map(&:key) - %i[test_tasks test_news test_site]).each { |key| GatherPack::Digests.unregister(key) }
    begin
      assert_not GatherPack::Digests.entries.any?(&:daily?)

      DeliverDailyDigestsJob.perform_now(morning)
      assert_empty sent_emails

      choose(@alice, :test_tasks, :daily)
      DeliverDailyDigestsJob.perform_now(morning + 1.day)
      assert_equal [ @alice.user.email ], sent_emails.map(&:second)
    ensure
      GatherPack::Digests.instance_variable_set(:@entries, registered)
    end
  end

  test "people choose only while summaries are on, and only for features that are on" do
    assert_empty GatherPack::Digests.personal_entries

    turn_on
    GatherPack::Digests.register(:badges, label: "Badges", delivery: -> { :daily }, build: ->(*) { })
    keys = %i[test_tasks test_news badges]
    assert_equal keys, GatherPack::Digests.personal_entries.map(&:key) & keys

    Settings[:feature_badges] = "false"
    assert_equal %i[test_tasks test_news], GatherPack::Digests.personal_entries.map(&:key) & keys
  end

  test "To do lists the reader's items, then each ward's in first-name order, by kind and soonest first" do
    turn_on
    zoe = ward("Zoe")
    sam = ward("Sam")
    give_wards(@alice, zoe, sam)
    to_do_source(:test_signups, [
      to_do(@alice, "Snack sheet", kind: "Sign-ups", due: Date.new(2026, 12, 5)),
      to_do(zoe, "Pit shift", kind: "Sign-ups", due: Date.new(2026, 12, 12))
    ], label: "Sign-ups", order: 20)
    to_do_source(:test_forms, [
      to_do(@alice, "Club rules", due: nil),
      to_do(@alice, "Field trip", due: Date.new(2026, 12, 10), link: "https://example.com/forms/1?a=1&b=2"),
      to_do(@alice, "Medical form", due: Date.new(2026, 12, 8)),
      to_do(sam, "Photo release", due: Date.new(2026, 12, 20)),
      to_do(@bob, "Not a ward's form")
    ])

    body = GatherPack::Digests.to_do_section(@alice).body

    assert_equal [ "You", "Sam", "Zoe" ], body.scan(%r{<h3>(.*?)</h3>}).flatten
    assert_equal [ "Forms", "Sign-ups", "Forms", "Sign-ups" ], body.scan(%r{<h4>(.*?)</h4>}).flatten
    you = body[/<h3>You<\/h3>(.*?)<h3>/m, 1]
    assert_equal [ "Medical form", "Field trip", "Club rules", "Snack sheet" ], you.scan(%r{<li>(?:<a [^>]*>)?([^<,]*)}).flatten
    assert_includes you, "<li>Medical form, due Tue Dec 8</li>"
    assert_includes you, "<li><a href=\"https://example.com/forms/1?a=1&amp;b=2\">Field trip</a>, due Thu Dec 10</li>"
    assert_includes you, "<li>Club rules, no deadline</li>"
    assert_not_includes body, "Not a ward's form"

    weekly = infodump_body(@alice)
    assert_includes weekly, "<h2>To do</h2><h3>You</h3>"
  end

  test "To do names wards in full when two share a first name" do
    sam_carter = ward("Sam", "Carter")
    sam_diaz = ward("Sam", "Diaz")
    riley = ward("Riley")
    give_wards(@alice, sam_carter, sam_diaz, riley)
    to_do_source(:test_forms, [ to_do(sam_diaz, "One"), to_do(sam_carter, "Two"), to_do(riley, "Three") ])

    body = GatherPack::Digests.to_do_section(@alice).body

    assert_equal [ "Riley", "Sam Carter", "Sam Diaz" ], body.scan(%r{<h3>(.*?)</h3>}).flatten
  end

  test "To do escapes plain text and keeps the feature's safe HTML" do
    helpers = ActionController::Base.helpers
    to_do_source(:test_forms, [
      to_do(@alice, helpers.safe_join([ helpers.content_tag(:strong, "Sign"), " <Field trip>" ])),
      to_do(@alice, "<b>Plain</b>")
    ])

    body = GatherPack::Digests.to_do_section(@alice).body

    assert_includes body, "<strong>Sign</strong> &lt;Field trip&gt;, no deadline"
    assert_includes body, "&lt;b&gt;Plain&lt;/b&gt;, no deadline"
  end

  test "To do has no section when nobody in the reader's list has anything" do
    turn_on
    to_do_source(:test_forms, [ to_do(@bob, "Someone else's form") ])

    assert_nil GatherPack::Digests.to_do_section(@alice)
    assert_not_includes infodump_body(@alice), "To do"
  end

  test "To do skips a source that raises and keeps the rest" do
    to_do_source(:test_forms, [ to_do(@alice, "Club rules") ])
    GatherPack::Digests.register_to_do(:test_broken, label: "Broken", order: 5, build: ->(_reader) { raise "broken" })

    body = GatherPack::Digests.to_do_section(@alice).body

    assert_includes body, "Club rules"
    assert_not_includes body, "Broken"
  end

  test "To do is a weekly section people may choose, offered only while a source is registered" do
    turn_on
    assert_nil GatherPack::Digests[:to_do]

    to_do_source(:test_forms, [])
    to_do_source(:test_forms, [], order: 15)
    to_do_source(:test_signups, [], label: "Sign-ups", order: 20)
    assert_equal :weekly, GatherPack::Digests[:to_do].delivery
    assert_equal "To do", GatherPack::Digests[:to_do].label
    assert_includes GatherPack::Digests.personal_entries.map(&:key), :to_do
    assert_equal [ [ :test_forms, 15 ], [ :test_signups, 20 ] ], GatherPack::Digests.to_do_sources.map { |s| [ s.key, s.order ] }

    GatherPack::Digests.unregister_to_do(:test_forms)
    assert GatherPack::Digests[:to_do]
    GatherPack::Digests.unregister_to_do(:test_signups)
    assert_nil GatherPack::Digests[:to_do]
    assert_not_includes GatherPack::Digests.personal_entries.map(&:key), :to_do
  end

  test "a person who turns To do off gets none in the Infodump" do
    turn_on
    @delivery[:test_news] = :off
    to_do_source(:test_forms, [ to_do(@alice, "Club rules") ])
    choose(@alice, :to_do, :off)

    infodump = Infodump.new(@alice)
    infodump.generate
    assert_no_enqueued_jobs(only: SendEmailJob) { infodump.send }
  end

  test "setup sets aside the sections registered before it, not its own" do
    assert_not_includes @registered.keys, :test_tasks
    assert_not_includes @registered.keys, :test_news
  end

  test "To do offers the daily digest, the Weekly Infodump or off, and reads each as the site's weekly" do
    turn_on
    to_do_source(:test_forms, [])

    assert_equal %i[daily weekly off], GatherPack::Digests[:to_do].offers
    assert_equal GatherPack::Digests::PERSONAL_DELIVERIES, GatherPack::Digests[:test_tasks].offers

    choose(@alice, :to_do, :each)
    assert_equal :weekly, GatherPack::Digests.delivery_for(:to_do, @alice)

    NoticePreference.find_by(person: @alice, key: "to_do").update!(delivery: "daily")
    assert_equal :daily, GatherPack::Digests.delivery_for(:to_do, @alice)
  end

  test "To do skips a source whose feature is off and is offered only while one is on" do
    turn_on
    to_do_source(:badges, [ to_do(@alice, "Earn a badge") ], label: "Badges", order: 30)

    assert_includes GatherPack::Digests.personal_entries.map(&:key), :to_do
    assert_includes GatherPack::Digests.to_do_section(@alice).body, "Earn a badge"

    Settings[:feature_badges] = "false"
    assert_not_includes GatherPack::Digests.personal_entries.map(&:key), :to_do
    assert_nil GatherPack::Digests.to_do_section(@alice)

    to_do_source(:test_forms, [ to_do(@alice, "Club rules") ])
    assert_includes GatherPack::Digests.personal_entries.map(&:key), :to_do
    body = GatherPack::Digests.to_do_section(@alice).body
    assert_includes body, "Club rules"
    assert_not_includes body, "Earn a badge"
  end

  test "To do leaves out anything a source returns that isn't a to-do item" do
    to_do_source(:test_forms, [ nil, "junk", to_do(@alice, "Club rules") ])
    to_do_source(:test_signups, [ to_do(@alice, "Snack sheet", kind: "Sign-ups") ], label: "Sign-ups", order: 20)

    body = GatherPack::Digests.to_do_section(@alice).body

    assert_includes body, "Club rules"
    assert_includes body, "Snack sheet"
    assert_not_includes body, "junk"
  end

  test "To do treats first names that differ only in case or spaces as shared, and orders them by full name" do
    sam_diaz = ward("Sam", "Diaz")
    sam_carter = ward(" sam ", "Carter")
    [ sam_diaz, sam_carter ].each { |sam| sam.update_column(:display_name, "") }
    give_wards(@alice, sam_diaz, sam_carter)
    to_do_source(:test_forms, [ to_do(sam_diaz, "One"), to_do(sam_carter, "Two") ])

    body = GatherPack::Digests.to_do_section(@alice).body

    assert_equal [ "sam Carter", "Sam Diaz" ], body.scan(%r{<h3>(.*?)</h3>}).flatten
  end
end
