require "test_helper"
require_relative "../support/form_concurrency"
require_relative "../support/settings_test_helper"

class FormResponsesConcurrencyTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include SettingsTestHelper
  include FormConcurrency

  # Lets a test pause a request once it has loaded the response, or once it
  # has first been authorized.
  module AfterLoad
    def authorize(...)
      super.tap { request.env.delete("test.after_authorize")&.call }
    end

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

  teardown do
    @restore_settings.call
    if @badge
      FormBadgeGrant.where(badge: @badge).destroy_all
      @badge.destroy!
    end
  end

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
        post_submit(session, after_load)
      end.each { |session| assert_submitted session }
    end

    assert_equal once_each(started: false), hooks
    assert_one_submission "active"
  end

  test "two submits at once with different answers on a waiting version submit one of them" do
    draft = @form.form_responses.create!(subject: @subject).start_submission!(@subject)
    draft.update!(answers: { @question.key => "Slim 1" }, status: :pending, submitted_at: 1.hour.ago, submitted_by: @subject)
    answers = [ "Slim 4", "Big John" ]

    hooks = count_hooks do
      # The second one reaches the submission while the first is activating it.
      locks_first(->(session, _) { submit(session, nil, answer: answers.first) }, ->(session, after_load) { submit(session, after_load, answer: answers.last) },
        at: "form_submissions - activated").each { |session| assert_submitted session }
    end

    assert_equal once_each(started: false), hooks
    submission = draft.reload
    assert submission.active?, "never back to a draft"
    assert_includes [ "Slim 4", "Big John" ], submission.answers[@question.key]
    assert_equal submission, draft.form_response.reload.active_submission
  end

  test "a save that loaded before a submit finished doesn't change the submitted answers" do
    @form.form_responses.create!(subject: @subject).start_submission!(@subject)

    hooks = count_hooks do
      slow, fast = overtaken do |session, after_load|
        after_load ? save(session, after_load, answer: "Big John") : submit(session, after_load)
      end
      assert_submitted fast
      assert_answers_not_saved slow
    end

    assert_equal once_each(started: false), hooks
    assert_one_submission "active"
  end

  test "a first save that loaded before a first submit finished starts no update when updates aren't allowed" do
    @form.update!(allow_updates: false)
    users(:one).update!(admin: false)

    slow, fast = overtaken { |session, after_load| after_load ? save(session, after_load, answer: "Big John") : submit(session, after_load) }

    assert_submitted fast
    assert_answers_not_saved slow
    assert_one_submission "active"
  end

  test "a content change that reaches a draft while it's being submitted sends it back to draft at the new version" do
    signature = @form.form_questions.create!(kind: :signature, label: "Consent", signer: "subject")
    # Someone else's submitted answers, so the change starts a new content version.
    other = people(:two)
    @form.form_audience_rules.create!(effect: :include, target_type: :person, person: other)
    other_draft = @form.form_responses.create!(subject: other).start_submission!(other)
    other_draft.update!(status: :pending, submitted_at: 1.hour.ago, answers: { @question.key => "Slim 1" })
    draft = @form.form_responses.create!(subject: @subject).start_submission!(@subject)
    old_version = @form.reload.content_version

    change = lambda do |_, after_load|
      ActiveRecord::Base.connection_pool.with_connection do
        after_load.call
        FormQuestion.find(signature.id).update!(label: "Parent consent")
      end
    end
    first, _ = locks_first(->(session, _) { submit(session, nil) }, change, at: "form_submissions - submitted")

    assert_equal 303, first.response.status
    new_version = @form.reload.content_version
    assert_operator new_version, :>, old_version
    draft.reload
    assert draft.draft?, "it was submitted against the old text, so it goes back to draft"
    assert_equal new_version, draft.form_version
    assert_equal "Slim 4", draft.answers[@question.key]
  end

  test "a submit that loaded before a signature finished doesn't submit again" do
    signature = @form.form_questions.create!(kind: :signature, label: "Consent", signer: "subject")
    draft = @form.form_responses.create!(subject: @subject).start_submission!(@subject)
    draft.update!(answers: { @question.key => "Slim 4" })
    draft.submit!(@subject, FormAccess.new(@subject, @subject, @form))

    hooks = count_hooks do
      slow, fast = overtaken do |session, after_load|
        if after_load
          post_submit(session, after_load)
        else
          session.post sign_form_response_path(@form, @subject), params: { question_id: signature.id, typed_name: "Alice Anderson" }
        end
      end
      assert_equal "Thank you. It's signed, and the response is complete.", fast.flash[:notice]
      assert_submitted slow
    end

    assert_equal({ "form_submissions - activated" => 1, "form_responses - completed" => 1 }, hooks)
    assert_one_submission "active"
  end

  test "a submit that loaded before a discard finished doesn't bring the draft back" do
    draft = @form.form_responses.create!(subject: @subject).start_submission!(@subject)
    draft.update!(answers: { @question.key => "Slim 4" })

    hooks = count_hooks do
      slow, _fast = overtaken do |session, after_load|
        if after_load
          post_submit(session, after_load)
        else
          session.post discard_form_response_path(@form, @subject)
        end
      end
      assert_equal 303, slow.response.status
    end

    assert_equal({}, hooks)
    assert_one_submission "discarded"
  end

  # The two ways a waiting version gets back to draft without a new
  # submitted_at, each racing both Submit buttons.
  TO_DRAFT = {
    "a content change" => ->(signature) { FormQuestion.find(signature.id).update!(label: "Parent consent") },
    "another Save for later" => ->(_) { save(signed_in_session, nil, answer: "Big John") }
  }.freeze
  SUBMITS = {
    "the response page's Submit button" => [ :post_submit, "it wasn't submitted" ],
    "the fill page's Submit button" => [ :submit, "your answers weren't saved" ]
  }.freeze

  TO_DRAFT.each do |change_name, change|
    SUBMITS.each do |submit_name, (press, outcome)|
      test "#{submit_name} that loaded a waiting version before #{change_name} sent it back to draft submits nothing" do
        draft, signature = waiting_version

        hooks = count_hooks do
          session = while_loaded(method(press)) { instance_exec(signature, &change) }
          assert_equal "This response changed while you had it open, so #{outcome}.", session.flash[:alert]
        end

        assert_equal({}, hooks)
        draft.reload
        assert draft.draft?, "not submitted again"
        assert_equal @form.reload.content_version, draft.form_version
      end
    end
  end

  test "a save that loaded before updates were turned off starts no update" do
    active_version
    users(:one).update!(admin: false)

    hooks = count_hooks do
      session = while_loaded(->(session, after_load) { save(session, after_load, answer: "Big John") }) { @form.update!(allow_updates: false) }
      assert_equal "You are not allowed to do that", session.flash[:notice]
    end

    assert_equal({}, hooks)
    assert_one_submission "active"
  end

  test "a first save that loaded before the form closed starts no draft" do
    @form.form_responses.create!(subject: @subject)
    users(:one).update!(admin: false)

    hooks = count_hooks do
      session = while_loaded(->(session, after_load) { save(session, after_load) }) { @form.update!(status: :closed) }
      assert_equal "You are not allowed to do that", session.flash[:notice]
    end

    assert_equal({}, hooks)
    assert_empty FormSubmission.uncached { FormSubmission.where(form_response: @form.form_responses).to_a }
  end

  # Nothing is inserted for a refused first save, so no hook or audit row
  # outlives the rolled-back transaction.
  {
    "the subject left the audience" => [ true, -> { FormAudienceRule.where(form: @form).destroy_all } ],
    "the form closed" => [ false, -> { @form.update!(status: :closed) } ]
  }.each do |name, (admin, change)|
    test "a first save authorized before #{name} starts no response" do
      users(:one).update!(admin: admin)

      hooks = count_hooks(HOOK_EVENTS + PAUSE_EVENTS) do
        session = while_loaded(->(session, after_authorize) { save(session, after_authorize, pause: "test.after_authorize") }) { instance_exec(&change) }
        assert_equal "You are not allowed to do that", session.flash[:notice]
      end

      assert_equal({}, hooks)
      assert_empty FormResponse.uncached { FormResponse.where(form_id: @form.id).to_a }
      assert_empty AuditLog.where(item_type: "FormResponse", created_at: @started_at..)
    end
  end

  test "a withdrawal that loaded before an update was started withdraws nothing" do
    active = active_version

    session = while_loaded(->(session, after_load) { post_action(session, after_load, :withdraw) }) { save(signed_in_session, nil, answer: "Big John") }

    assert_equal "This response changed while you had it open, so it wasn't withdrawn.", session.flash[:alert]
    assert active.reload.active?
    assert_equal active, active.form_response.reload.active_submission
    assert_equal [ "active", "draft" ], FormSubmission.uncached { active.form_response.form_submissions.map(&:status) }
  end

  test "a withdrawal that loaded before another one finished does nothing" do
    active_version

    slow, fast = overtaken { |session, after_load| post_action(session, after_load, :withdraw) }

    assert_match "The response was withdrawn.", fast.flash[:notice]
    assert_equal "This response changed while you had it open, so it wasn't withdrawn.", slow.flash[:alert]
    assert_one_submission "withdrawn"
  end

  test "a discard that loaded before a submit finished discards nothing" do
    @form.form_responses.create!(subject: @subject).start_submission!(@subject).update!(answers: { @question.key => "Slim 4" })

    slow, fast = overtaken { |session, after_load| after_load ? post_action(session, after_load, :discard) : post_submit(session, nil) }

    assert_submitted fast
    assert_equal "This response changed while you had it open, so nothing was discarded.", slow.flash[:alert]
    assert_one_submission "active"
  end

  test "a signature that loaded before the answers were submitted again isn't given" do
    draft, signature = waiting_version

    session = while_loaded(->(session, after_load) { sign(session, after_load, signature) }) { post_submit(signed_in_session, nil) }

    assert_equal "These answers were submitted again after you opened them. Please read them again before signing.", session.flash[:alert]
    assert draft.reload.pending?
    assert_empty draft.form_signatures
  end

  test "a signature that loaded before the answers changed isn't given" do
    draft, signature = waiting_version

    session = while_loaded(->(session, after_load) { sign(session, after_load, signature) }) { save(signed_in_session, nil, answer: "Big John") }

    assert_equal "This version isn't waiting for signatures.", session.flash[:alert]
    assert draft.reload.draft?
    assert_empty draft.form_signatures.select(&:standing?)
  end

  # Each action is authorized again once it holds the response's lock, from
  # the form and subject as they are then. These requests pause once they've
  # first been authorized.
  AUTHORIZED = "test.after_authorize"

  test "a submit that loaded before the form closed submits nothing" do
    draft = @form.form_responses.create!(subject: @subject).start_submission!(@subject)
    draft.update!(answers: { @question.key => "Slim 4" })
    users(:one).update!(admin: false)

    refused { while_loaded(->(session, after_load) { post_submit(session, after_load, pause: AUTHORIZED) }) { @form.update!(status: :closed) } }

    assert draft.reload.draft?
    assert_nil draft.submitted_at
  end

  test "a discard that loaded before the subject left the form's audience discards nothing" do
    draft = @form.form_responses.create!(subject: @subject).start_submission!(@subject)
    users(:one).update!(admin: false)

    refused { while_loaded(->(session, after_load) { post_action(session, after_load, :discard, pause: AUTHORIZED) }) { @form.form_audience_rules.destroy_all } }

    assert draft.reload.draft?
  end

  test "a withdrawal that loaded before updates were turned off withdraws nothing" do
    active = active_version
    users(:one).update!(admin: false)

    refused { while_loaded(->(session, after_load) { post_action(session, after_load, :withdraw, pause: AUTHORIZED) }) { @form.update!(allow_updates: false) } }

    assert active.reload.active?
    assert_equal active, active.form_response.reload.active_submission
  end

  test "a signature that loaded before the signing grant was revoked isn't given" do
    with_settings(feature_badges: "true") do
      grant = respond_grant_for(people(:two))
      signature = @form.form_questions.create!(kind: :signature, label: "Leader check", signer: "leader")
      draft = active_version
      assert draft.pending?

      refused do
        while_loaded(->(session, after_load) { sign(session, after_load, signature, typed_name: "Bob Baker", pause: AUTHORIZED) }, user: users(:two)) { grant.destroy! }
      end

      assert draft.reload.pending?
      assert_empty draft.form_signatures
    end
  end

  test "a signature that loaded before the signer's badge was taken away isn't given" do
    with_settings(feature_badges: "true") do
      respond_grant_for(people(:two))
      signature = @form.form_questions.create!(kind: :signature, label: "Leader check", signer: "leader")
      draft = active_version
      assert draft.pending?

      refused do
        while_loaded(->(session, after_load) { sign(session, after_load, signature, typed_name: "Bob Baker", pause: AUTHORIZED) }, user: users(:two)) do
          @badge.badge_assignments.destroy_all
        end
      end

      assert draft.reload.pending?
      assert_empty draft.form_signatures
    end
  end

  test "a grant holder's submit that loaded before their badge was taken away submits nothing" do
    with_settings(feature_badges: "true") do
      respond_grant_for(people(:two))
      draft = @form.form_responses.create!(subject: @subject).start_submission!(@subject)
      draft.update!(answers: { @question.key => "Slim 4" })

      refused do
        while_loaded(->(session, after_load) { post_submit(session, after_load, pause: AUTHORIZED) }, user: users(:two)) do
          @badge.badge_assignments.destroy_all
        end
      end

      assert draft.reload.draft?
      assert_nil draft.submitted_at
    end
  end

  test "a signature that loaded before its question's signer changed isn't given" do
    with_settings(feature_badges: "true") do
      respond_grant_for(people(:two))
      signature = @form.form_questions.create!(kind: :signature, label: "Leader check", signer: "leader")
      @form.form_questions.create!(kind: :signature, label: "Coach check", signer: "leader")
      draft = active_version
      # A change the form hasn't published yet, so the signer change below
      # leaves the waiting version as it is.
      @question.update!(label: "Sandwich order")
      draft.reload.submit!(@subject, FormAccess.new(@subject, @subject, @form))
      assert draft.reload.pending?

      session = nil
      hooks = count_hooks(HOOK_EVENTS + PAUSE_EVENTS) do
        session = while_loaded(->(session, after_load) { sign(session, after_load, signature, typed_name: "Bob Baker", pause: AUTHORIZED) }, user: users(:two)) do
          FormQuestion.find(signature.id).update!(signer: "subject")
        end
      end

      assert_equal "You can't sign this.", session.flash[:alert]
      assert_equal({}, hooks)
      assert draft.reload.pending?
      assert_equal draft.form_version, @form.reload.content_version, "the waiting version wasn't moved"
      assert_empty draft.form_signatures
    end
  end

  test "a save that loaded before a question's level stopped matching the form's doesn't write that question" do
    with_settings(feature_badges: "true") do
      respond_grant_for(people(:two))
      @form.update!(respond_permission: :self)
      own = @form.form_questions.create!(kind: :input, label: "Shoe size", data_type: :string, write_permission: :self)
      draft = @form.form_responses.create!(subject: @subject).start_submission!(@subject)

      session = while_loaded(->(session, after_load) {
        session.patch form_response_path(@form, @subject), env: { AUTHORIZED => after_load },
          params: { save: "Save for later", form_response: { answers: { @question.key => "Slim 4", own.key => "11" } } }
      }, user: users(:two)) { @form.update!(respond_permission: :family) }

      assert_redirected(session, edit_form_response_path(@form, @subject))
      assert_equal({ @question.key => "Slim 4" }, draft.reload.answers)
    end
  end

  # Under the old lock order a submit locked the submission, then the
  # response, while a save locked the response, then the submission.
  test "a save and a submit at once don't deadlock when the submit locks first" do
    @form.form_responses.create!(subject: @subject)

    hooks = count_hooks do
      sessions = locks_first(->(session, _) { submit(session, nil) }, ->(session, after_load) { save(session, after_load, answer: "Big John") },
        at: "form_submissions - submitted")
      sessions.each { |session| assert_equal 303, session.response.status }
    end

    assert_equal once_each, hooks
    assert_one_submission "active"
  end

  test "a save and the response page's Submit button at once don't deadlock when the submit locks first" do
    @form.form_responses.create!(subject: @subject).start_submission!(@subject).update!(answers: { @question.key => "Slim 4" })

    hooks = count_hooks do
      sessions = locks_first(->(session, _) { post_submit(session, nil) }, ->(session, after_load) { save(session, after_load, answer: "Big John") },
        at: "form_submissions - submitted")
      sessions.each { |session| assert_equal 303, session.response.status }
    end

    assert_equal once_each(started: false), hooks
    assert_one_submission "active"
  end

  test "a save and a submit at once don't deadlock when the save locks first" do
    @form.form_responses.create!(subject: @subject).start_submission!(@subject)

    hooks = count_hooks do
      sessions = locks_first(->(session, _) { save(session, nil) }, ->(session, after_load) { post_submit(session, after_load) },
        at: "form_submissions - update")
      sessions.each { |session| assert_equal 303, session.response.status }
    end

    assert_equal once_each(started: false), hooks
    assert_one_submission "active"
  end

  private

  def save(session, after_load, answer: "Slim 4", pause: "test.after_load")
    patch_answers(session, after_load, { save: "Save for later" }, answer, pause)
  end

  def submit(session, after_load, answer: "Slim 4")
    patch_answers(session, after_load, { submit: "Submit" }, answer)
  end

  # `pause` is where after_load is called: test.after_load or test.after_authorize.
  def patch_answers(session, after_load, button, answer, pause = "test.after_load")
    session.patch form_response_path(@form, @subject), env: { pause => after_load },
      params: { form_response: { answers: { @question.key => answer } } }.merge(button)
  end

  # The response page's Submit button.
  def post_submit(session, after_load, pause: "test.after_load")
    session.post submit_form_response_path(@form, @subject), env: { pause => after_load }
  end

  # The response page's Withdraw or Discard button.
  def post_action(session, after_load, action, pause: "test.after_load")
    session.post public_send("#{action}_form_response_path", @form, @subject), env: { pause => after_load }
  end

  def sign(session, after_load, signature, typed_name: "Alice Anderson", pause: "test.after_load")
    session.post sign_form_response_path(@form, @subject), env: { pause => after_load },
      params: { question_id: signature.id, typed_name: typed_name }
  end

  # Gives `person` (no admin, and no leader of the subject) a badge whose
  # grant lets them fill in this form's responses. Returns the grant.
  def respond_grant_for(person)
    @badge = Badge.create!(name: "Form helper", short: "FH", color: "#336699", badge_type: badge_types(:one), permission: :added_by_admin)
    @badge.badge_assignments.create!(person: person)
    @form.form_badge_grants.create!(badge: @badge, access: :respond)
  end

  # Runs the request in the block (returning its session), which was allowed
  # when it loaded the response, and checks it was refused as it would have
  # been then, with no hooks run and no response, submission or signature
  # changed. The refusal is a redirect: 302 here, 303 for refused changes
  # where feature/security-series is merged.
  def refused
    audited = -> { AuditLog.where(item_type: %w[ FormResponse FormSubmission FormSignature ]).count }
    audit_rows = audited.call
    session = nil
    hooks = count_hooks(HOOK_EVENTS + PAUSE_EVENTS) { session = yield }

    assert session.response.redirect?, "expected a redirect, got #{session.response.status}"
    assert_equal "You are not allowed to do that", session.flash[:notice]
    assert_equal({}, hooks)
    assert_equal audit_rows, audited.call
  end

  # A submitted version waiting for the subject's signature.
  def waiting_version
    signature = @form.form_questions.create!(kind: :signature, label: "Consent", signer: "subject")
    [ active_version, signature ]
  end

  # A submitted version: active, unless the form asks for a signature.
  def active_version
    draft = @form.form_responses.create!(subject: @subject).start_submission!(@subject)
    draft.update!(answers: { @question.key => "Slim 4" })
    draft.submit!(@subject, FormAccess.new(@subject, @subject, @form))
    draft.reload
  end

  # The other request loads the response and waits; the first one runs
  # until the hook `at`, holding the locks it has by then, and stays there
  # until the other one is waiting on a lock. Each request is a block taking
  # (session, after_load). Returns their sessions, first first.
  def locks_first(first, other, at:)
    first_session, other_session = signed_in_session, signed_in_session
    other_loaded, go, paused = Queue.new, Queue.new, Queue.new
    other_thread = in_thread { other.call(other_session, -> { other_loaded << true; go.pop(timeout: 10) }) }
    assert other_loaded.pop(timeout: 10), "the other request didn't get as far as loading the response"
    first_thread = in_thread do
      pause_at(at, paused)
      first.call(first_session, nil)
    end
    assert paused.pop(timeout: 10), "the first request didn't reach #{at}"
    go << true
    [ first_thread, other_thread ].each(&:value)
    [ first_session, other_session ]
  ensure
    # On a failure, let the requests finish before teardown cleans up.
    go << true
    [ first_thread, other_thread ].compact.each { |thread| thread.join(15) }
  end

  def signed_in_session(user = users(:one))
    open_session.tap do |session|
      session.host! "localhost"
      sign_in user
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
  def overtaken(&request)
    fast = signed_in_session
    slow = while_loaded(request) { request.call(fast, nil) }
    [ slow, fast ]
  end

  # The request (a block taking session and after_load) loads the response,
  # then waits while the block runs. Returns its session.
  def while_loaded(request, user: users(:one))
    session = signed_in_session(user)
    loaded, finished = Queue.new, Queue.new
    thread = in_thread { request.call(session, -> { loaded << true; finished.pop(timeout: 10) }) }
    assert loaded.pop(timeout: 10), "the request didn't get as far as loading the response"
    yield
    finished << true
    thread.value
    session
  ensure
    # On a failure, let the request finish before teardown cleans up.
    finished&.push(true)
    thread&.join(15)
  end

  def assert_redirected(session, path)
    assert_equal path, URI(session.response.location).path
  end

  def assert_submitted(session)
    assert_equal 303, session.response.status
    assert_redirected(session, form_response_path(@form, @subject))
    assert_equal "Thank you. Your response was submitted.", session.flash[:notice]
  end

  def assert_answers_not_saved(session)
    assert_equal 303, session.response.status
    assert_equal "This response changed while you had it open, so your answers weren't saved.", session.flash[:alert]
  end

  def assert_one_submission(status)
    responses = FormResponse.uncached { FormResponse.where(form_id: @form.id).to_a }
    assert_equal 1, responses.size
    submissions = FormSubmission.uncached { FormSubmission.where(form_response_id: responses.first.id).to_a }
    assert_equal [ [ 1, status ] ], submissions.map { |submission| [ submission.number, submission.status ] }
    assert_equal({ @question.key => "Slim 4" }, submissions.first.answers)
  end
end
