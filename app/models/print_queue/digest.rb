# One person's 3D Printing section of a summary: new requests for the print
# team, and what happened to the requests they made, follow or are printing
# since the last one. Built for the daily email and the Weekly Infodump
# (GatherPack::Digests) and for the print queue's own daily email when
# Summaries is off.
#
# It holds only what they weren't already emailed about: urgent notices
# (PrintNotices) reach everyone who gets a summary as they happen.
#
#   digest = PrintQueue::Digest.new(person, since: 1.day.ago)
#   digest.empty?
#   digest.body      # HTML, everything people typed escaped
module PrintQueue
  class Digest
    include ERB::Util

    # Timeline entries that can wait for a summary. A comment also reaches
    # whoever has a print of the request.
    ACTIONS = %w[taken expected_changed given_back commented].freeze

    attr_reader :person, :since

    # The section for GatherPack::Digests, or nil when there's nothing for
    # the person.
    def self.section(person, since:)
      return unless PrintQueue.enabled?

      digest = new(person, since: since)
      return if digest.empty?

      GatherPack::Digests::Section.new(heading: PrintQueue::SECTION, body: digest.body,
        link: Rails.application.routes.url_helpers.print_queue_requests_url, link_label: "Open 3D print requests")
    end

    def initialize(person, since:)
      @person = person
      @since = since
    end

    def empty?
      new_requests.empty? && changes.empty?
    end

    # Requests sent, or sent again, since then by someone else, with
    # something still to take, in queue order. One that was needed soon when
    # it was sent, or was changed to be since, was emailed at once.
    def new_requests
      @new_requests ||= if access.prints?
        PrintRequest.to_take.where(id: sent.keys).includes(:requested_by).reject { |print_request| emailed_at_once?(print_request) }
      else
        []
      end
    end

    # [request, entries] for each request with news, newest first. Their own
    # actions don't count, as no notice tells them of those.
    def changes
      @changes ||= begin
        asking = asking_ids
        events = PrintRequestEvent.where(action: ACTIONS, created_at: since..).where("actor_id IS DISTINCT FROM ?", person.id)
        events = events.where(print_request_id: asking).or(events.where(action: "commented", print_request_id: access.held_request_ids.to_a))
        by_request = events.includes(:actor).order(:created_at).to_a.reject { |event| told_already?(event) }.group_by(&:print_request_id)
        requests = PrintRequest.where(id: by_request.keys).includes(print_parts: :print_jobs).index_by(&:id)
        by_request.sort_by { |_, entries| entries.last.created_at }.reverse.map { |id, entries| [ requests.fetch(id), entries ] }
      end
    end

    def body
      html = +""
      html << part("New 3D print requests", new_requests) do |print_request|
        "#{link_to_request(print_request)}, #{sent[print_request.id].sent_again? ? "sent again" : "asked"} by #{h(print_request.requested_by.display_name)}#{h(needed_by_text(print_request))}"
      end
      html << part("Your 3D prints", changes) do |(print_request, entries)|
        "#{link_to_request(print_request)}: #{h(news(entries).join("; "))}. Now: #{h(print_request.state_words)}"
      end
      html
    end

    private

    def access
      @access ||= PrintQueue::Access.for(person)
    end

    # { request id => the entry for when it was last sent }
    def sent
      @sent ||= PrintRequestEvent.where(action: "submitted", created_at: since..).where("actor_id IS DISTINCT FROM ?", person.id)
        .order(:created_at).index_by(&:print_request_id)
    end

    def emailed_at_once?(print_request)
      sent_at = sent[print_request.id].created_at
      told_at = needed_soon_notices[print_request.id]
      return true if told_at && told_at >= sent_at

      PrintQueue::Reminders.soon?(needed_by_when_sent(print_request), today: PrintQueue.local(sent_at).to_date)
    end

    # { request id => when the print team was last told it's needed soon },
    # by an edit (PrintQueue::EventNotices) or the reminder
    def needed_soon_notices
      @needed_soon_notices ||= PrintNoticeMark.where(kind: %w[needed_soon now_needed_soon], print_request_id: sent.keys)
        .group(:print_request_id).maximum(:sent_at)
    end

    # The date it had then: what the first change to it since replaced.
    def needed_by_when_sent(print_request)
      edit = date_edits[print_request.id]&.find { |event| event.created_at > sent[print_request.id].created_at }
      return print_request.needed_by if edit.nil?

      edit.field_changes["needed_by"].first&.to_date
    end

    def date_edits
      @date_edits ||= PrintRequestEvent.where(action: "edited", print_request_id: sent.keys, created_at: since..)
        .where("field_changes ? 'needed_by'").order(:created_at).group_by(&:print_request_id)
    end

    # Their own requests, and those they follow and can still see.
    def asking_ids
      ids = PrintRequest.where(requested_by_id: person.id).pluck(:id)
      followed = access.sees_all? ? PrintRequestFollower.where(person_id: person.id).pluck(:print_request_id) : []
      ids | followed
    end

    # Someone put this person's own print back in the queue: they were told
    # at once.
    def told_already?(event)
      event.action == "given_back" && event.print_people.include?(person)
    end

    def news(entries)
      comments, steps = entries.partition { |event| event.action == "commented" }
      lines = steps.map { |event| step_text(event) }
      lines << "#{comments.size} new #{"comment".pluralize(comments.size)}" if comments.any?
      lines
    end

    def step_text(event)
      what = Array(event.field_changes["prints"]).map { |print| "#{print["quantity"]} × #{print["part"]}" }.to_sentence
      case event.action
      when "taken" then "#{event.actor&.display_name || "Someone"} took #{what}#{date_text(event)}"
      when "expected_changed" then "new date for #{what}#{date_text(event)}"
      when "given_back" then "#{what} went back in the queue"
      end
    end

    def date_text(event)
      date = Array(event.field_changes["expected_on"]).last
      date ? ", expected #{day(Date.iso8601(date))}" : ""
    end

    def part(heading, rows)
      return "" if rows.empty?

      "<h3>#{h(heading)}</h3><ul>#{rows.map { |row| "<li>#{yield(row)}</li>" }.join}</ul>"
    end

    def needed_by_text(print_request)
      print_request.needed_by ? ", needed by #{day(print_request.needed_by)}" : ""
    end

    def day(date)
      date.strftime("%a %b %-d")
    end

    def link_to_request(print_request)
      url = Rails.application.routes.url_helpers.print_queue_request_url(print_request)
      "<a href=\"#{h(url)}\">#{h(print_request.display_title)}</a> (#{h(print_request.number_text)})"
    end
  end
end
