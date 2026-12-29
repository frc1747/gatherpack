# Every change to a 3D print request, its parts and its prints. Screens,
# jobs and connected apps all call these; nothing else sets a status.
#
#   PrintQueue::Actions.take(print_request, by: person, expected_on: Date.tomorrow)
#
# Each one checks that the person (by:) may do it, takes the request's row
# lock, makes the change and writes its timeline entry in one transaction,
# and raises PrintQueue::Refused with a message to show when it can't be
# done. by: nil is the site itself, allowed only where an action says so.
#
# Actions::Requests, ::Parts and ::Prints hold them; what they share is here.
module PrintQueue
  module Actions
    extend Requests
    extend Parts
    extend Prints

    NOT_ALLOWED = "You can't do that on this request.".freeze
    GONE = "Someone just changed this. Look again, then try once more.".freeze

    class << self
      private

      def refuse(message)
        raise PrintQueue::Refused, message
      end

      def access(person)
        PrintQueue::Access.for(person)
      end

      def allow(allowed, message = NOT_ALLOWED)
        refuse(message) unless allowed
      end

      # Runs the block in a transaction holding the request's row lock, with
      # the request as it is now. A refusal undoes everything in the block.
      def change(print_request, &block)
        change_all([ print_request ], &block)
      end

      # Locks in one order, so two changes to the same requests can't each
      # wait for the other.
      def change_all(print_requests)
        PrintRequest.transaction(requires_new: true) do
          print_requests.sort_by(&:id).each(&:lock!)
          yield.tap { print_requests.each { |print_request| print_request.print_parts.reset } }
        end
      rescue ActiveRecord::RecordInvalid => e
        refuse(e.record.errors.full_messages.to_sentence)
      rescue ActiveRecord::RecordNotFound
        refuse(GONE)
      end

      # As #change, for one print and its request.
      def change_print(print)
        print_request = print.print_part.print_request
        change(print_request) do
          print.reload
          yield print_request
        end
      end

      # As #change_all, for several prints: yields each request with its own.
      def change_prints(prints)
        prints = Array(prints).uniq
        refuse("Choose at least one print.") if prints.empty?

        by_request = prints.group_by { |print| print.print_part.print_request }
        change_all(by_request.keys) do
          prints.each(&:reload)
          by_request.each { |print_request, own| yield print_request, own }
          prints
        end
      end

      # Writes the timeline entry. prints: those it covers or affects.
      def log(print_request, action, by:, part: nil, prints: [], changes: {}, comment: nil)
        prints = Array(prints)
        only = prints.first if prints.one?
        covered = prints.map { |print| { "id" => print.id, "part" => print.print_part.name, "quantity" => print.quantity } }
        changes = changes.merge("prints" => covered) if covered.any?
        print_request.events.create!(action: action.to_s, actor: by, print_part: part || only&.print_part, print_job: only,
          field_changes: changes, comment: comment.to_s.strip.presence)
      end

      # Marks the request done once nothing is left to print and every print
      # has been collected.
      def finish_if_done(print_request, by:)
        return unless print_request.open? || print_request.changes_requested?

        parts = print_request.print_parts.reload.includes(:print_jobs).to_a
        return if parts.empty? || parts.any? { |part| part.still_to_print.positive? || !part.live_prints.all?(&:collected?) }

        from = print_request.status
        print_request.update!(status: :done, finished_at: Time.current)
        log(print_request, :done, by: by, changes: { "status" => [ from, "done" ] })
      end

      # Whether a flag is on, as a form or a caller sends it: "0", "false",
      # blank and nil are off.
      def on?(value)
        ActiveModel::Type::Boolean.new.cast(value) || false
      end

      def whole_number(value, message)
        Integer(value.to_s.strip, 10)
      rescue ArgumentError
        refuse(message)
      end
    end
  end
end
