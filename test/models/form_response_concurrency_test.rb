require "test_helper"

class FormResponseConcurrencyTest < ActiveSupport::TestCase
  # Each thread needs its own connection, which has to see committed rows.
  self.use_transactional_tests = false

  setup do
    @form = Form.create!(title: "Concurrent starts", team: teams(:one))
    @response = @form.form_responses.create!(subject: people(:one))
  end

  teardown do
    ids = [ @form.id, @response.id, *@response.form_submissions.reload.ids ]
    @form.destroy!
    AuditLog.where(item_id: ids).delete_all
  end

  test "two starts at once take turns and share one draft" do
    barrier = Concurrent::CyclicBarrier.new(2)
    inserts = Concurrent::AtomicFixnum.new
    count_inserts = ->(*, payload) { inserts.increment if payload[:sql].start_with?('INSERT INTO "form_submissions"') }

    first, second = ActiveSupport::Notifications.subscribed(count_inserts, "sql.active_record") do
      2.times.map do
        Thread.new do
          ActiveRecord::Base.connection_pool.with_connection do
            # Both have seen that there's no open submission.
            response = FormResponse.includes(:form_submissions).find(@response.id)
            barrier.wait(5)
            response.start_submission!(people(:one))
          end
        end.tap { |thread| thread.report_on_exception = false }
      end.map(&:value)
    end

    assert_equal first, second
    assert first.draft?
    assert_equal [ first ], FormSubmission.where(form_response_id: @response.id).to_a
    assert_equal 1, inserts.value, "the second start waits for the first instead of colliding with it"
  end
end
