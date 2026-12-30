class FormResponsesController < InternalController
  before_action :require_feature
  before_action :set_response

  # GET /forms/1/responses/:subject_id
  def show
    authorize @response
    @submissions = @response.persisted? ? @response.form_submissions.includes(:submitted_by, :created_by, form_signatures: %i[ signer form_question ]).reverse : []
  end

  # GET /forms/1/responses/:subject_id/edit
  def edit
    authorize @response
    # Nothing is saved until Save or Submit, so Cancel leaves no draft behind.
    @submission = @response.open_submission ||
      FormSubmission.new(form_response: @response, answers: @response.starting_answers, form_version: @form.content_version, based_on: @response.active_submission)
    @errors = {}
  end

  # PATCH /forms/1/responses/:subject_id
  # Saves the answers, and submits them when the Submit button was pressed,
  # signing them too when the submitter typed their name in a signature box.
  def update
    authorize @response
    @errors = {}
    loaded = Loaded.from(@response)

    FormResponse.transaction do
      if @response.new_record?
        # Before anything is inserted, so a refused first save runs no hooks
        # and writes no audit row (the versions database isn't rolled back).
        authorize_current FormResponse.new(form: Form.uncached { Form.find(@form.id) }, subject: @subject), :update?
        save_new_response
      end
      # The lock every change to a response's submissions takes first
      # (FormSubmission#while_unchanged). It re-reads the response.
      @response.lock!
      next unless unchanged_since?(loaded)

      # Again, from the re-read response and form, in case the form closed,
      # updates were turned off or the subject left its audience after this
      # request was authorized. It comes before a draft is started, so a
      # refused request runs no hooks.
      authorize_locked :update?
      @submission = @response.open_submission || @response.start_submission!(current_person)

      shown = @submission.shown_digest(access)
      @errors = @submission.assign_answers(params.dig(:form_response, :answers)&.to_unsafe_h || {}, access)
      @errors.merge!(signature_name_errors) if params[:submit].present?
      raise ActiveRecord::Rollback if @errors.any?

      @submission.save!
      @response.sync_status!
      if params[:submit].present?
        @submit_errors = @submission.submit!(current_person, access)
        sign_submitted if @submit_errors.empty? && params[:shown] == shown
      end
    end
    return redirect_changed(loaded, "your answers weren't saved") unless @submission
    return render_edit_with_errors if @errors.any?

    if params[:submit].present?
      @errors = @submit_errors
      return render_edit_with_errors if @errors.any?

      redirect_to form_response_path(@form, @subject), notice: submitted_notice, status: :see_other
    else
      redirect_to edit_form_response_path(@form, @subject), notice: "Your answers were saved. They aren't submitted yet.", status: :see_other
    end
  end

  # POST /forms/1/responses/:subject_id/submit
  def submit
    authorize @response
    @submission = @response.open_submission
    loaded = Loaded.from(@response)
    @errors = while_authorized(:submit?, -> { loaded.open_unchanged?(@response.open_submission) }) do
      @submission.submit!(current_person, access)
    end
    if @errors.any?
      redirect_to edit_form_response_path(@form, @subject), alert: "Some required questions need an answer first.", status: :see_other
    elsif @submission.pending? || @submission.active?
      redirect_to form_response_path(@form, @subject), notice: submitted_notice, status: :see_other
    else
      redirect_to form_response_path(@form, @subject), alert: changed_alert("it wasn't submitted"), status: :see_other
    end
  end

  # POST /forms/1/responses/:subject_id/discard
  def discard
    authorize @response
    submission = @response.open_submission
    loaded = Loaded.from(@response)
    discarded = while_authorized(:discard?, -> { loaded.open_unchanged?(@response.open_submission) }) do
      submission.discard!(by: current_person)
    end
    unless discarded
      return redirect_to form_response_path(@form, @subject), alert: changed_alert("nothing was discarded"), status: :see_other
    end

    notice = @response.active_submission ? "The unsubmitted update was discarded. The submitted answers are unchanged." : "The draft was discarded."
    redirect_to form_response_path(@form, @subject), notice: notice, status: :see_other
  end

  # POST /forms/1/responses/:subject_id/withdraw
  def withdraw
    authorize @response
    # Another request may have withdrawn it since this one loaded the response.
    submission = @response.active_submission
    loaded = Loaded.from(@response)
    withdrawn = while_authorized(:withdraw?, -> { @response.active_submission_id == loaded.active_id && @response.open_submission.nil? }) do
      submission&.active? && submission.withdraw!(by: current_person)
    end
    unless withdrawn
      return redirect_to form_response_path(@form, @subject), alert: changed_alert("it wasn't withdrawn"), status: :see_other
    end

    redirect_to form_response_path(@form, @subject), notice: "The response was withdrawn. Fill in the form again to replace it; it starts from the withdrawn answers.", status: :see_other
  end

  # POST /forms/1/responses/:subject_id/sign
  def sign
    authorize @response
    submission = @response.open_submission
    question = @form.signature_questions.detect { |candidate| candidate.id == params[:question_id] }
    error = if submission.nil? || question.nil?
      "There's nothing to sign."
    else
      loaded = Loaded.from(@response)
      unchanged = -> { loaded.open_unchanged?(@response.open_submission) && !@response.open_submission.signature_for(question) }
      while_authorized(:sign?, unchanged) do
        # As the form is now: who signs it may have changed since it loaded.
        current = @response.form.signature_questions.detect { |candidate| candidate.id == question.id }
        next "There's nothing to sign." unless current

        submission.sign!(current, signer: current_person, typed_name: params[:typed_name], access: access,
          ip_address: request.remote_ip, user_agent: request.user_agent)
      end
    end

    if error
      redirect_to form_response_path(@form, @subject), alert: error, status: :see_other
    elsif submission.reload.active?
      redirect_to form_response_path(@form, @subject), notice: "Thank you. It's signed, and the response is complete.", status: :see_other
    else
      redirect_to form_response_path(@form, @subject), notice: "Thank you. It's signed. It's still waiting for #{submission.waiting_for.to_sentence}.", status: :see_other
    end
  end

  # What a response looked like when the request loaded it.
  Loaded = Data.define(:open_id, :open_status, :open_form_version, :open_submitted_at, :active_id, :submitted_at) do
    def self.from(response)
      open = response.open_submission
      new(open_id: open&.id, open_status: open&.status, open_form_version: open&.form_version, open_submitted_at: open&.submitted_at,
        active_id: response.active_submission_id, submitted_at: response.form_submissions.filter_map(&:submitted_at).max)
    end

    # Whether `submission` is the open one as it was loaded: a waiting
    # version sent back to draft keeps its submitted_at.
    def open_unchanged?(submission)
      submission.present? && [ submission.id, submission.status, submission.form_version, submission.submitted_at ] ==
        [ open_id, open_status, open_form_version, open_submitted_at ]
    end
  end

  private
    def set_response
      @form = Form.find(params[:form_id])
      @subject = Person.find(params[:subject_id])
      @response = @form.form_responses.includes(:form_submissions).find_or_initialize_by(subject: @subject)
    end

    def current_person
      current_user.person
    end

    # From the form and subject as this request loaded them, until the
    # response is locked (#authorize_locked): then as they were re-read.
    def access
      @access ||= FormAccess.new(current_person, @subject, @form)
    end

    # Authorizes `query` again, as the database is now: a new policy (not
    # the one Pundit cached, which keeps the form as first loaded), no cached
    # queries, and the viewer re-read, since their person keeps the badges,
    # teams and admin flag it first loaded. current_person is that re-read
    # person from then on.
    def authorize_current(response, query)
      FormResponse.uncached do
        current_user.reload
        authorize response, query, policy_class: FormResponsePolicy
      end
    end

    # With the response locked and re-read, authorizes `query` again from it
    # and its re-read form and subject, in case the form closed, updates were
    # turned off, the subject left its audience or a grant was revoked after
    # this request was authorized. Question permissions and signing roles
    # follow the same re-read access from then on.
    def authorize_locked(query)
      authorize_current @response, query
      @access = FormAccess.new(current_person, @response.subject, @response.form)
    end

    # Runs the block holding the response's lock, the one every change to its
    # submissions takes first (FormSubmission#while_unchanged). While the
    # response is as this request loaded it (`unchanged`), `query` is
    # authorized again first (#authorize_locked). Once it has changed the
    # block's own check finds that and changes nothing, so the request gets
    # the same "it changed" answer as before. Keep the submission the block
    # acts on from before: locking re-reads the response's submissions.
    def while_authorized(query, unchanged)
      FormResponse.transaction do
        @response.lock!
        authorize_locked query if unchanged.call
        yield
      end
    end

    # Another request may be saving the same first response; if so, use that
    # one (#update authorizes it again). The savepoint keeps the surrounding
    # transaction usable.
    def save_new_response
      FormResponse.transaction(requires_new: true) { @response.save! }
    rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
      @response = FormResponse.uncached { @form.form_responses.find_by(subject: @subject) } || raise
    end

    # With the response locked and re-read, whether it's as this request
    # loaded it: not when another request submitted, discarded, withdrew or
    # sent the open one back to draft in between. A draft another request
    # has just started (and not submitted) is shared.
    def unchanged_since?(loaded)
      open = @response.open_submission
      if loaded.open_id
        loaded.open_unchanged?(open)
      else
        @response.active_submission_id == loaded.active_id && open&.submitted_at.nil?
      end
    end

    # Nothing was saved because another request changed the response first.
    # When this was a Submit and the other request submitted it (a Submit
    # pressed twice), say so.
    def redirect_changed(loaded, outcome)
      @submission = @response.form_submissions.select(&:submitted_at).max_by(&:submitted_at)
      if params[:submit].present? && (@submission&.pending? || @submission&.active?) &&
          (loaded.submitted_at.nil? || @submission.submitted_at > loaded.submitted_at)
        redirect_to form_response_path(@form, @subject), notice: submitted_notice, status: :see_other
      else
        redirect_to form_response_path(@form, @subject), alert: changed_alert(outcome), status: :see_other
      end
    end

    def changed_alert(outcome)
      "This response changed while you had it open, so #{outcome}."
    end

    # The names typed in the fill page's signature boxes, for the questions
    # the submitter signs themselves: { question => name }. Recording a paper
    # signature stays on the response's page.
    def typed_signatures
      names = params[:signatures].respond_to?(:to_unsafe_h) ? params[:signatures].to_unsafe_h : {}
      @response.form.signature_questions.filter_map do |question|
        name = names[question.key].to_s
        [ question, name ] if name.present? && access.signs_on_fill_page?(question)
      end.to_h
    end

    def signature_name_errors
      typed_signatures.to_h { |question, name| [ question.key, @submission.typed_name_error(current_person, name) ] }.compact
    end

    # Signs what was just submitted. A signature that can't be given any more
    # is left for the response's page, which asks for it again.
    def sign_submitted
      typed_signatures.each do |question, name|
        error = @submission.sign!(question, signer: current_person, typed_name: name, access: access, ip_address: request.remote_ip, user_agent: request.user_agent)
        @signed = true unless error
      end
    end

    def submitted_notice
      if @submission.active?
        "Thank you. Your response was #{"signed and " if @signed}submitted."
      elsif @submission.missing_signatures.any? { |question| access.can_sign?(question) }
        "Your answers were submitted. Please sign below to finish."
      else
        "Your answers were submitted. It's waiting for #{@submission.waiting_for.to_sentence} before it's complete."
      end
    end

    def render_edit_with_errors
      flash.now[:alert] = "Please check the answers marked below."
      render :edit, status: :unprocessable_entity
    end

    def require_feature
      redirect_to root_path, notice: "Forms are turned off" unless GatherPack::Features.enabled?(:forms)
    end
end
