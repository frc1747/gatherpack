# Prepended to PrintNotices from config/initializers/print_queue_push.rb.
# Every 3D print notice also goes to the phones of the people it is for, on
# top of the emails. Who hears about what is decided by PrintNotices; this
# only follows it. The emails are queued first, and a failure here can't stop
# them. A person needs no email address or email gateway to get a push.
module PrintQueuePushConnector
  ENTRY_POINTS = %i[
    submitted sent_again now_needed_soon taken expected_changed given_back ready
    changes_requested declined cancelled file_replaced edited problem commented
    needed_soon overdue overdue_managers not_picked_up digest
  ].freeze
  # About prints of several requests, so there's no one request to open.
  OVERDUE = %i[overdue overdue_managers].freeze

  ENTRY_POINTS.each do |name|
    define_method(name) do |*args, **options|
      @push_about = [ name, args.first ]
      super(*args, **options)
    ensure
      @push_about = nil
    end
  end

  private
    # Returns how many people the notice reached by email, push or both, so
    # a reminder is marked as sent when only a push went out.
    def deliver(people, subject, by: nil)
      emailed = super
      recipients = people.compact.uniq.reject { |person| person == by }
      pushed = push(recipients, subject)
      reached = pushed | (emailed.positive? ? recipients.select { |person| person.user&.email.present? } : [])
      reached.size
    end

    # The people a push was queued for.
    def push(recipients, subject)
      return [] unless PrintQueue.enabled? && GatherPack::PushChannel.available? && @push_about && recipients.any?

      path = push_path_for(*@push_about)
      recipients.select do |person|
        GatherPack::PushChannel.deliver(person, topic: :print_queue, title: subject, path: path).to_i.positive?
      end
    rescue StandardError => e
      Rails.logger.error("3D print phone notifications failed: #{e.class}: #{e.message}")
      []
    end

    # Overdue prints open To print. The summary (sent to a person) opens the
    # requests list, or To print for someone who may not open that: they left
    # the print team with a print still in hand. Everything else is about one
    # request and opens it.
    def push_path_for(name, subject)
      urls = Rails.application.routes.url_helpers
      if OVERDUE.include?(name) then urls.print_queue_prints_path
      elsif subject.is_a?(PrintRequest) then urls.print_queue_request_path(subject)
      elsif PrintRequestPolicy.new(subject.user, PrintRequest).index? then urls.print_queue_requests_path
      else urls.print_queue_prints_path
      end
    end
end
