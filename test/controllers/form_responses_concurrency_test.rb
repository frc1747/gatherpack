require "test_helper"
require_relative "../support/form_concurrency"
require_relative "../support/settings_test_helper"

class FormResponsesConcurrencyTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include SettingsTestHelper
  include FormConcurrency

  # Lets a test pause a request once it has loaded the response.
  module AfterLoad
    private

    def set_response
      super
      request.env["test.after_load"]&.call
    end
  end
  FormResponsesController.prepend(AfterLoad)

  setup do
    @restore_settings = SettingsTestHelper.apply(feature_forms: "true")
    users(:one).update!(admin: true)
  end

  teardown { @restore_settings.call }

  # What's there before the two requests arrive.
  STARTS = {
    "no response yet" => -> { },
    "a response with no draft" => -> { @form.form_responses.create!(subject: @subject) },
    "a draft" => -> { @form.form_responses.create!(subject: @subject).start_submission!(@subject) }
  }.freeze

  STARTS.each do |name, start|
    test "two saves at once with #{name} share one draft" do
      instance_exec(&start)

      at_once { |session, after_load| save(session, after_load) }.each do |session|
        assert_equal 303, session.response.status
        assert_redirected(session, edit_form_response_path(@form, @subject))
      end
      assert_one_submission "draft"
    end

    test "two submits at once with #{name} submit once" do
      instance_exec(&start)

      hooks = count_hooks do
        at_once { |session, after_load| submit(session, after_load) }.each { |session| assert_submitted session }
      end

      assert_equal once_each(started: name != "a draft"), hooks
      assert_one_submission "active"
    end

    test "a submit that loaded before another one finished, with #{name}, does nothing" do
      instance_exec(&start)

      hooks = count_hooks do
        overtaken { |session, after_load| submit(session, after_load) }.each { |session| assert_submitted session }
      end

      assert_equal once_each(started: name != "a draft"), hooks
      assert_one_submission "active"
    end
  end

  test "two presses of the response page's Submit button at once submit once" do
    response = @form.form_responses.create!(subject: @subject)
    response.start_submission!(@subject).update!(answers: { @question.key => "Slim 4" })

    hooks = count_hooks do
      at_once do |session, after_load|
        session.post submit_form_response_path(@form, @subject), env: { "test.after_load" => after_load }
      end.each { |session| assert_submitted session }
    end

    assert_equal once_each(started: false), hooks
    assert_one_submission "active"
  end

  private

  def save(session, after_load)
    patch_answers(session, after_load, save: "Save for later")
  end

  def submit(session, after_load)
    patch_answers(session, after_load, submit: "Submit")
  end

  def patch_answers(session, after_load, button)
    session.patch form_response_path(@form, @subject), env: { "test.after_load" => after_load },
      params: { form_response: { answers: { @question.key => "Slim 4" } } }.merge(button)
  end

  def signed_in_session
    open_session.tap do |session|
      session.host! "localhost"
      sign_in users(:one)
      session.get form_response_path(@form, @subject)
    end
  end

  # Two requests, neither going on until both have loaded the response.
  def at_once
    sessions = [ signed_in_session, signed_in_session ]
    barrier = Concurrent::CyclicBarrier.new(2)
    sessions.map { |session| in_thread { yield session, -> { barrier.wait(5) } } }.each(&:value)
    sessions
  end

  # The first request loads the response, then waits while the second one
  # runs from start to finish.
  def overtaken
    slow, fast = signed_in_session, signed_in_session
    loaded, finished = Queue.new, Queue.new
    thread = in_thread { yield slow, -> { loaded << true; finished.pop(timeout: 10) } }
    assert loaded.pop(timeout: 10), "the first request didn't get as far as loading the response"
    yield fast, nil
    finished << true
    thread.value
    [ slow, fast ]
  end

  def assert_redirected(session, path)
    assert_equal path, URI(session.response.location).path
  end

  def assert_submitted(session)
    assert_equal 303, session.response.status
    assert_redirected(session, form_response_path(@form, @subject))
    assert_equal "Thank you. Your response was submitted.", session.flash[:notice]
  end

  def assert_one_submission(status)
    responses = FormResponse.uncached { FormResponse.where(form_id: @form.id).to_a }
    assert_equal 1, responses.size
    submissions = FormSubmission.uncached { FormSubmission.where(form_response_id: responses.first.id).to_a }
    assert_equal [ [ 1, status ] ], submissions.map { |submission| [ submission.number, submission.status ] }
    assert_equal({ @question.key => "Slim 4" }, submissions.first.answers)
  end
end
