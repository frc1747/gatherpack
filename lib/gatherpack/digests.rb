require_relative "digests/to_do"

module GatherPack
  # Summaries: what a person should hear about from each feature, gathered
  # into one daily email per person, the Weekly Infodump, or both. A feature
  # registers a section and says how it goes out with delivery:, usually from
  # the notice setting on its own setup page; the feature_digests flag turns
  # it all on.
  #
  # A feature registers its section in its initializer's to_prepare block,
  # guarded so it still works where this seam isn't merged:
  #
  #   GatherPack::Digests.register(:my_feature,
  #     label: "My feature",
  #     delivery: -> { Settings[:my_feature_notice] == "weekly" ? :weekly : :daily },
  #     build: ->(person, since:) {
  #       things = MyThing.waiting_for(person).where(created_at: since..)
  #       next if things.none?
  #
  #       GatherPack::Digests::Section.new(
  #         body: "<ul>#{things.map { |t| "<li>#{ERB::Util.h(t.name)}</li>" }.join}</ul>",
  #         link: Rails.application.routes.url_helpers.my_things_url)
  #     }) if defined?(GatherPack::Digests)
  #
  # delivery returns :each, :daily, :weekly (the Weekly Infodump), :both or
  # :off; anything else counts as :off. :each means no summary section: the
  # feature emails as things happen. build returns nil when there's nothing
  # for the person, or a Section. The heading (the label when left out) and
  # link are escaped here; the body is HTML, so the feature escapes anything
  # people typed.
  #
  # Each person may choose differently for themselves on the Email notices
  # page, unless the section is registered with personal: false; offers:
  # narrows what they may choose (PERSONAL_DELIVERIES by default). The key
  # names the section's feature: the page offers a section only while a
  # feature with that key is on (or when there's no such feature). A feature
  # that emails as things happen asks who wants that:
  #
  #   GatherPack::Digests.delivery_for(:my_feature, person) == :each
  #
  # Keep the feature's own daily email, and skip it only while the seam
  # handles the section:
  #
  #   return if defined?(GatherPack::Digests) && GatherPack::Digests.handles?(:my_feature)
  #
  # Things someone has to do go in the shared "To do" section instead, which
  # groups every feature's items by who has to act: the reader ("You"), then
  # each of their wards. A feature registers a to-do source; order places its
  # kind among the others:
  #
  #   GatherPack::Digests.register_to_do(:my_feature, label: "My things", order: 30,
  #     build: ->(reader) {
  #       MyThing.owed_by([ reader, *reader.wards ]).map do |thing|
  #         GatherPack::Digests::ToDo.new(person: thing.person, kind: "My things",
  #           text: ActionController::Base.helpers.safe_join([ "Finish ", content_tag(:strong, thing.name) ]),
  #           due: thing.due_on, link: Rails.application.routes.url_helpers.my_thing_url(thing))
  #       end
  #     }) if defined?(GatherPack::Digests)
  #
  # build returns ToDo items (see digests/to_do.rb); items for anyone but the
  # reader and their wards are left out. Like a section, a source whose key
  # names a feature is skipped while that feature is off, so build needn't
  # check the flag. The section is weekly unless a person chooses the daily
  # digest or off, and is offered only while a source's feature is on.
  module Digests
    DELIVERIES = %i[each daily weekly both off].freeze
    # What a person may choose for themselves. :both stays a site choice.
    PERSONAL_DELIVERIES = %i[each daily weekly off].freeze

    LABELS = {
      each: "An email each time",
      daily: "In the daily digest",
      weekly: "In the Weekly Infodump",
      both: "In the daily digest and the Weekly Infodump",
      off: "Off"
    }.freeze

    Entry = Data.define(:key, :label, :delivery_proc, :build, :personal, :offers) do
      def delivery
        value = delivery_proc.call.to_s.strip.downcase.to_sym
        DELIVERIES.include?(value) ? value : :off
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { digest: key })
        :off
      end

      def daily?
        %i[daily both].include?(delivery)
      end

      def weekly?
        %i[weekly both].include?(delivery)
      end

      # Whether the section's feature is on. A key that isn't a feature's
      # counts as on. To do is on while any of its sources is.
      def available?
        return GatherPack::Digests.to_do_sources.any?(&:available?) if key == TO_DO_KEY

        GatherPack::Digests.feature_on?(key)
      end
    end

    Section = Data.define(:heading, :body, :link, :link_label) do
      def initialize(body:, heading: nil, link: nil, link_label: nil)
        super
      end
    end

    TO_DO_KEY = :to_do

    ToDoSource = Data.define(:key, :label, :order, :build) do
      # Whether the source's feature is on, as for a section.
      def available?
        GatherPack::Digests.feature_on?(key)
      end
    end

    @entries = {}
    @to_do_sources = {}

    class << self
      def register(key, label:, delivery:, build:, personal: true, offers: PERSONAL_DELIVERIES)
        key = key.to_sym
        @entries[key] = Entry.new(key, label, delivery, build, personal, offers.map(&:to_sym) & PERSONAL_DELIVERIES)
      end

      def unregister(key)
        @entries.delete(key.to_sym)
      end

      def entries
        @entries.values
      end

      # Adds a feature's items to the "To do" section, registering the
      # section with the first source.
      def register_to_do(key, label:, order:, build:)
        @to_do_sources[key.to_sym] = ToDoSource.new(key.to_sym, label, order, build)
        return if @entries.key?(TO_DO_KEY)

        register(TO_DO_KEY, label: "To do", delivery: -> { :weekly }, offers: %i[daily weekly off],
          build: ->(person, since:) { GatherPack::Digests.to_do_section(person) })
      end

      # Removes a source, and the section with the last one.
      def unregister_to_do(key)
        @to_do_sources.delete(key.to_sym)
        unregister(TO_DO_KEY) if @to_do_sources.empty?
      end

      # The registered to-do sources, in kind order.
      def to_do_sources
        @to_do_sources.values.sort_by { |source| [ source.order, source.label.to_s ] }
      end

      # The "To do" section for the reader, or nil when nobody in their list
      # has anything to do. Sources whose feature is off are skipped, as are
      # a source that raises and anything a source returns that isn't a ToDo.
      def to_do_section(reader)
        items = to_do_sources.select(&:available?).flat_map do |source|
          Array(source.build.call(reader)).grep(ToDo).map { |item| [ source.order, item ] }
        rescue StandardError => e
          Rails.error.report(e, handled: true, context: { digest: TO_DO_KEY, to_do: source.key, person_id: reader.id })
          []
        end

        body = ToDoList.new(reader, items).to_html
        Section.new(body: body) if body
      end

      def [](key)
        @entries[key.to_sym]
      end

      def enabled?
        GatherPack::Features.enabled?(:digests)
      end

      # Whether the feature with this key is on. A key that isn't a
      # feature's counts as on.
      def feature_on?(key)
        feature = GatherPack::Features.all.find { |f| f.key == key }
        feature.nil? || feature.enabled?
      end

      # True while summaries are on and the section is registered: the
      # feature leaves its section to this seam and doesn't send its own
      # daily email.
      def handles?(key)
        enabled? && @entries.key?(key.to_sym)
      end

      # The sections a person may choose for themselves on the Email notices
      # page: personal ones whose feature is on, while summaries are on.
      def personal_entries
        return [] unless enabled?

        entries.select { |entry| entry.personal && entry.available? }
      end

      # How the section reaches the person: their own choice while summaries
      # are on and the section is personal and offers it, else the site's.
      # :off for a section that isn't registered.
      def delivery_for(key, person, choices = nil)
        entry = self[key]
        return :off unless entry

        choices ||= choices_for(person)
        choice = choices[entry.key] if entry.personal
        entry.offers.include?(choice) ? choice : entry.delivery
      end

      # The person's own choices by section key, empty while summaries are
      # off.
      def choices_for(person)
        return {} unless enabled? && person

        NoticePreference.where(person_id: person.id).each_with_object({}) do |preference, choices|
          choices[preference.key.to_sym] = preference.delivery.to_sym if preference.valid_delivery?
        end
      end

      # Whether anyone might get a daily email: a section goes out daily for
      # the site, or someone chose the daily digest for a personal one.
      def any_daily?
        return true if entries.any?(&:daily?)

        keys = entries.select(&:personal).map { |entry| entry.key.to_s }
        enabled? && NoticePreference.where(key: keys, delivery: "daily").exists?
      end

      # Puts the email choices on the person's Notifications page as a card,
      # while there's something to choose. Called only where
      # GatherPack::NotificationSections exists.
      def register_notification_section(sections = GatherPack::NotificationSections)
        sections.register(:email_notices, partial: "email_notices/form", position: 10,
          visible: ->(_user) { GatherPack::Digests.personal_entries.any? })
      end

      # Whether the choices are on the Notifications page rather than their
      # own page.
      def on_notifications_page?
        defined?(GatherPack::NotificationSections) && GatherPack::NotificationSections.registered.key?(:email_notices) ? true : false
      end

      # The daily email's HTML for the person, or nil when no daily section
      # has anything for them.
      def daily_content(person, since:, on: Date.current)
        sections = render_sections(entries_for(person, %i[daily both]), person, since: since)
        return if sections.empty?

        "<h1>#{on.strftime("%B %d")} Update for #{ERB::Util.h(person.display_name)}</h1>#{sections}"
      end

      # Called from Infodump#generate after the announcements. Appends the
      # weekly sections that have something for the person and says whether
      # it added any.
      def append_weekly(content, person, since: 7.days.ago)
        return false unless enabled?

        sections = render_sections(entries_for(person, %i[weekly both]), person, since: since)
        return false if sections.empty?

        content << sections
        true
      end

      private

      def entries_for(person, deliveries)
        choices = choices_for(person)
        entries.select { |entry| deliveries.include?(delivery_for(entry.key, person, choices)) }
      end

      def render_sections(entries, person, since:)
        entries.filter_map { |entry| render(entry, build(entry, person, since)) }.join
      end

      def build(entry, person, since)
        entry.build.call(person, since: since)
      rescue StandardError => e
        # One broken section shouldn't stop everyone's summary.
        Rails.error.report(e, handled: true, context: { digest: entry.key, person_id: person.id })
        nil
      end

      def render(entry, section)
        return if section.nil? || section.body.blank?

        html = +"<h2>#{ERB::Util.h(section.heading.presence || entry.label)}</h2>#{section.body}"
        if section.link.present?
          label = section.link_label.presence || "Open #{entry.label}"
          html << "<p><a href=\"#{ERB::Util.h(section.link)}\">#{ERB::Util.h(label)}</a></p>"
        end
        html
      end
    end
  end
end
