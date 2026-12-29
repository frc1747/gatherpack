# Sends the notice for each timeline entry of a 3D print request, from the
# print_request_event.gatherpack notification (subscribed in
# config/initializers/print_queue_notices.rb). The notices themselves are
# PrintNotices.
#
# They go out after the change is committed, so a notice never describes
# something that was rolled back, and one that fails to send is reported
# and doesn't undo the change. One action writes one entry for a request
# however many prints it covers, so it sends one notice.
#
# Started and printed send nothing: ready is the one that matters.
module PrintQueue
  class EventNotices
    # What the fields of an "edited" entry are called; the rest read as
    # their column does.
    FIELD_NAMES = { "url" => "Link", "orientation" => "Which way up", "must_fit" => "Must fit exactly", "infill_percent" => "Infill (%)" }.freeze

    def self.handle(event)
      return unless PrintQueue.enabled?

      Rails.error.handle(context: { notice: event.action, print_request_id: event.print_request_id }) { new(event).notify }
    end

    def initialize(event)
      @event = event
    end

    def notify
      case event.action
      when "submitted" then notices.submitted(print_request, by: actor) if print_request.open?
      when "taken" then notices.taken(print_request, prints, by: actor)
      when "expected_changed" then notices.expected_changed(print_request, prints, by: actor)
      when "given_back" then notices.given_back(print_request, prints, comment: event.comment, by: actor)
      when "dropped_off" then notices.ready(print_request, prints, by: actor)
      when "changes_requested" then notices.changes_requested(print_request, comment: event.comment, by: actor)
      when "declined" then notices.declined(print_request, holders: holders, comment: event.comment, by: actor)
      when "cancelled" then notices.cancelled(print_request, holders: holders, comment: event.comment, by: actor)
      when "file_replaced" then notify_file_replaced
      when "edited" then notices.edited(print_request, part, holders: event.print_people, changes: change_lines, by: actor)
      when "file_added" then notices.edited(print_request, part, holders: event.print_people, changes: [ "File added: #{filename}" ], by: actor)
      when "file_removed" then notify_file_removed
      when "problem" then notices.problem(print_request, prints, comment: event.comment, by: actor)
      when "commented" then notices.commented(print_request, comment: event.comment, by: actor)
      end
    end

    private

    attr_reader :event

    delegate :actor, to: :event

    def notices
      @notices ||= PrintNotices.new
    end

    # As it is now that the change is saved.
    def print_request
      @print_request ||= PrintRequest.find(event.print_request_id)
    end

    def prints
      @prints ||= event.prints
    end

    def part
      event.print_part
    end

    # Whoever's print the change stopped, and whoever still has one that
    # was already printed.
    def holders
      event.print_people | PrintQueue::Recipients.holders(print_request)
    end

    def filename
      Array(event.field_changes["filename"]).last
    end

    def notify_file_replaced
      notices.file_replaced(print_request, part, holders: event.print_people, reprint: event.field_changes["reprint"], by: actor)
    end

    # The entry doesn't name the prints it affects.
    def notify_file_removed
      notices.edited(print_request, part, holders: PrintQueue::Recipients.holders(part), changes: [ "File removed: #{filename}" ], by: actor)
    end

    def change_lines
      event.field_changes.except("prints").filter_map do |field, pair|
        next unless pair.is_a?(Array)

        "#{FIELD_NAMES[field] || field.humanize}: #{pair.map { |value| value.presence || "blank" }.join(" → ")}"
      end
    end
  end
end
