require "test_helper"
require_relative "../support/form_concurrency"

class FormSubmissionConcurrencyTest < ActiveSupport::TestCase
  include FormConcurrency

  setup do
    @response = @form.form_responses.create!(subject: @subject)
    @draft = @response.start_submission!(@subject)
    @draft.update!(answers: { @question.key => "Slim 4" })
  end

  test "two submits at once submit once" do
    barrier = Concurrent::CyclicBarrier.new(2)
    results = nil

    hooks = count_hooks do
      results = 2.times.map do
        in_thread do
          ActiveRecord::Base.connection_pool.with_connection do
            submission = FormSubmission.find(@draft.id)
            barrier.wait(5)
            [ submit(submission), submission.status ]
          end
        end
      end.map(&:value)
    end

    assert_equal [ [ {}, "active" ] ] * 2, results
    assert_equal once_each(started: false), hooks
  end

  test "a submit of a waiting version that was just submitted does nothing" do
    @form.form_questions.create!(kind: :signature, label: "Consent", signer: "subject")
    stale = FormSubmission.find(@draft.id)
    hooks = count_hooks do
      assert_equal({}, submit(FormSubmission.find(@draft.id)))
      assert_equal({}, submit(stale))
    end

    assert_equal({ "form_submissions - submitted" => 1 }, hooks)
    assert stale.pending?
  end

  test "a waiting version can still be submitted again later" do
    @form.form_questions.create!(kind: :signature, label: "Consent", signer: "subject")

    hooks = count_hooks do
      submit(FormSubmission.find(@draft.id))
      submit(FormSubmission.find(@draft.id))
    end

    assert_equal({ "form_submissions - submitted" => 2 }, hooks)
  end

  private

  def submit(submission)
    submission.submit!(@subject, FormAccess.new(@subject, @subject, submission.form))
  end
end
