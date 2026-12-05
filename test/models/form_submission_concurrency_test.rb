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

  test "a signature given after this copy loaded the signatures isn't given again" do
    consent = @form.form_questions.create!(kind: :signature, label: "Consent", signer: "subject")
    @form.form_questions.create!(kind: :signature, label: "Leader check", signer: "leader")
    submit(FormSubmission.find(@draft.id))
    stale = FormSubmission.find(@draft.id)
    assert_nil stale.signature_for(consent)

    assert_nil sign(FormSubmission.find(@draft.id), consent)
    assert_equal "This has already been signed.", sign(stale, consent)
    assert_equal 1, FormSignature.where(form_submission_id: @draft.id).count
  end

  test "a signature's role is worked out under the lock, from the access given" do
    consent = @form.form_questions.create!(kind: :signature, label: "Consent", signer: "subject")
    submit(FormSubmission.find(@draft.id))

    assert_nil FormSubmission.find(@draft.id).sign!(consent, signer: @subject, typed_name: "Alice Anderson", access: access_with_role(locked: :leader))
    assert_equal [ "leader" ], FormSignature.where(form_submission_id: @draft.id).map(&:signer_role)
  end

  test "a signature whose access has no role under the lock isn't given" do
    consent = @form.form_questions.create!(kind: :signature, label: "Consent", signer: "subject")
    submit(FormSubmission.find(@draft.id))

    hooks = count_hooks do
      assert_equal "You can't sign this.", FormSubmission.find(@draft.id).sign!(consent, signer: @subject, typed_name: "Alice Anderson", access: access_with_role(locked: nil))
    end

    assert_equal({}, hooks)
    assert_empty FormSignature.where(form_submission_id: @draft.id)
    assert FormSubmission.find(@draft.id).pending?
  end

  private

  # The subject's access, except that once the response is locked (in a
  # transaction: these tests have no wrapping one) the signing role is
  # `locked`, as if the access had been re-read there.
  def access_with_role(locked:)
    FormAccess.new(@subject, @subject, @form).tap do |access|
      access.define_singleton_method(:signing_role) do |question|
        FormResponse.connection.transaction_open? ? locked : super(question)
      end
    end
  end

  def sign(submission, question)
    submission.sign!(question, signer: @subject, typed_name: "Alice Anderson", access: FormAccess.new(@subject, @subject, submission.form))
  end

  def submit(submission)
    submission.submit!(@subject, FormAccess.new(@subject, @subject, submission.form))
  end
end
