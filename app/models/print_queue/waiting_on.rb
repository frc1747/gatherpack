# Who is waiting on what, for one person. To print, Home and the dashboard
# card all read it, so they can't disagree.
#
#   waiting = PrintQueue::WaitingOn.for(person)   # memoized for the web request
#   waiting.todos            # Row structs, ASAP first, then by needed_by (none last)
#   waiting.todo_count
#   waiting.mine_to_print    # their prints not handed over yet, soonest first
#   waiting.waiting_count    # requests with something to take (print team)
#   waiting.active_requests  # their own and followed requests not yet over
#
# Rows are one per request, except :overdue, which is one for all the
# person's late prints:
#
#   :update   sent back to them, with the comment
#   :fix      they said they'd fix a part's design
#   :collect  prints ready to pick up, with the places they're at
#   :overdue  prints past the date they gave
#
# It loads the requests once, with their parts and prints, so the number of
# queries doesn't grow with the number of requests.
module PrintQueue
  class WaitingOn
    Row = Struct.new(:kind, :print_request, :count, :needed_by, :asap, :comment, :places, :prints, keyword_init: true)

    attr_reader :person

    def self.for(person)
      return new(person) if person.nil?

      PrintQueue::Current.waiting_on[person.id] ||= new(person)
    end

    def initialize(person)
      @person = person
      @access = PrintQueue::Access.for(person)
    end

    def todos
      @todos ||= (update_rows + fix_rows + collect_rows + overdue_rows)
        .sort_by { |row| [ row.asap ? 0 : 1, row.needed_by ? 0 : 1, row.needed_by || Date.new(0) ] }
    end

    def todo_count
      todos.size
    end

    def mine_to_print
      @mine_to_print ||= if person.nil?
        []
      else
        PrintJob.in_hand.where(person_id: person.id)
          .includes(:printer, :print_file, print_part: %i[print_request print_material print_color print_strength print_files])
          .order(Arel.sql("expected_on ASC NULLS LAST"), :taken_at, :id).to_a
      end
    end

    def waiting_count
      @waiting_count ||= access.prints? || access.manages? ? PrintRequest.to_take.count : 0
    end

    # Drafts only their own; most recently changed first.
    def active_requests
      @active_requests ||= mine.reject(&:finished?).sort_by { |print_request| -print_request.updated_at.to_f }
    end

    def any?
      todos.any? || active_requests.any?
    end

    private

    attr_reader :access

    def update_rows
      sent_back = own.select(&:changes_requested?)
      return [] if sent_back.empty?

      comments = PrintRequestEvent.where(print_request_id: sent_back.map(&:id), action: "changes_requested")
        .order(:created_at).pluck(:print_request_id, :comment).to_h
      sent_back.map { |print_request| row(:update, print_request, comment: comments[print_request.id]) }
    end

    def fix_rows
      own.select(&:open?).filter_map do |print_request|
        count = print_request.print_parts.count(&:waiting_for_file?)
        row(:fix, print_request, count: count) if count.positive?
      end
    end

    def collect_rows
      mine.filter_map do |print_request|
        ready = print_request.print_parts.flat_map(&:print_jobs).select(&:ready?)
        next if ready.empty?

        row(:collect, print_request, count: ready.sum(&:quantity), prints: ready,
          places: ready.filter_map { |print| print.pickup_place&.name }.uniq)
      end
    end

    def overdue_rows
      late = mine_to_print.select(&:overdue?)
      late.empty? ? [] : [ Row.new(kind: :overdue, count: late.size, needed_by: late.filter_map(&:expected_on).min, prints: late) ]
    end

    def row(kind, print_request, **details)
      Row.new(kind: kind, print_request: print_request, needed_by: print_request.needed_by, asap: print_request.asap?, **details)
    end

    def own
      mine.select { |print_request| access.requester?(print_request) }
    end

    # Their own requests and those they follow and can still see. Requests
    # that are over only count while something is waiting to be picked up.
    def mine
      @mine ||= if person.nil?
        []
      else
        scope = PrintRequest.where(requested_by_id: person.id)
        if access.sees_all?
          followed = PrintRequestFollower.where(person_id: person.id).select(:print_request_id)
          scope = scope.or(PrintRequest.where.not(status: :draft).where(id: followed))
        end
        ready = PrintPart.where(id: PrintJob.ready.select(:print_part_id)).select(:print_request_id)
        scope.and(PrintRequest.unfinished.or(PrintRequest.where(id: ready)))
          .includes(:requested_by, print_parts: { print_jobs: %i[pickup_place person] }).to_a
      end
    end
  end
end
