require "test_helper"
require "support/print_queue_world"

# Taking holds a real row lock, so this runs outside the usual test
# transaction: each thread gets its own database connection, as two web
# requests do, and the test cleans up what it made.
class PrintQueue::TakingAtOnceTest < ActiveSupport::TestCase
  include PrintQueueWorld

  self.use_transactional_tests = false

  setup do
    @started_at = Time.current
    @seeded = PrintQueue::Lists.models.reject(&:exists?)
    @had_team_type = TeamType.exists?
    @world = build_print_queue_world
  end

  teardown do
    parts = PrintPart.where(print_request_id: PrintRequest.where(requested_by_id: @world.people.map(&:id)).select(:id))
    requests = PrintRequest.where(requested_by_id: @world.people.map(&:id)).ids
    PrintRequestEvent.where(print_request_id: requests).delete_all
    PrintJob.where(print_part_id: parts.ids).delete_all
    PrintFile.where(print_part_id: parts.ids).destroy_all
    PrintPart.where(print_request_id: requests).delete_all
    PrintRequest.where(id: requests).delete_all
    Membership.where(team_id: @world.teams.map(&:id)).delete_all
    users = @world.people.map(&:user_id)
    Person.where(id: @world.people.map(&:id)).delete_all
    User.where(id: users).delete_all
    @world.teams.reverse_each(&:delete)
    TeamType.delete_all unless @had_team_type
    @seeded.each(&:delete_all)
    AuditLog.where(created_at: @started_at..).delete_all
  end

  def in_thread(&block)
    Thread.new { ActiveRecord::Base.connection_pool.with_connection(&block) }.tap { |thread| thread.report_on_exception = false }
  end

  # What came of a take: how many it got, or why it was refused.
  def take(print_request_id, person, **options)
    PrintQueue::Actions.take(PrintRequest.find(print_request_id), by: person, expected_on: Date.current, **options).sum(&:quantity)
  rescue PrintQueue::Refused => e
    e.message
  end

  test "two people taking the same parts at the same moment can't take more than is left" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "Bracket", quantity: 3 } ])
      part = print_request.print_parts.first
      barrier = Concurrent::CyclicBarrier.new(2)

      results = [ @world.printer_a, @world.printer_b ].map do |person|
        in_thread do
          barrier.wait(5)
          take(print_request.id, person, parts: { part.id => 2 })
        end
      end.map(&:value)

      assert_equal 1, results.count(2), results.inspect
      assert_match(/Someone just took this. Still to print: 1 × Bracket/, results.find { |result| result != 2 })
      assert_equal 1, part.reload.still_to_print
    end
  end

  test "the second waits for the first, then sees what it took" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "Bracket", quantity: 3 } ])
      taken = Queue.new
      release = Queue.new
      first = in_thread do
        PrintRequest.transaction do
          take(print_request.id, @world.printer_a).tap do
            taken << true
            release.pop
          end
        end
      end
      taken.pop
      second = in_thread { take(print_request.id, @world.printer_b) }
      sleep 0.3
      assert second.alive?, "waits for the lock"

      release << true
      assert_equal 3, first.value
      assert_match(/Nothing is left to take/, second.value)
      assert_equal 3, PrintJob.where(print_part: print_request.print_parts).sum(:quantity)
    end
  end
end
