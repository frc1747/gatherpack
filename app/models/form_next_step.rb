# Who has to act next on a form for one subject, and where they go to do
# it. Remind (FormReminderSender) and the Weekly Infodump's "To do" use the
# same rules: the subject acts when they can respond or their own signature
# is outstanding; guardians act when only they can respond or a guardian's
# signature is outstanding.
class FormNextStep
  KIND = "Forms".freeze

  attr_reader :form

  def initialize(form)
    @form = form
  end

  def subject_acts?(subject)
    AudienceLevels.reaches?(form.respond_permission, :subject) || outstanding_signers(subject).include?(:subject)
  end

  # Guardians are the only ones who can act: the subject can't respond, or a
  # guardian's signature is outstanding.
  def guardians_needed?(subject)
    outstanding_signers(subject).include?(:guardian) ||
      (guardians_respond? && !subject_acts?(subject))
  end

  def guardians_respond?
    AudienceLevels.reaches?(form.respond_permission, :guardian)
  end

  # Who still has to sign a submitted response: :subject and/or :guardian.
  def outstanding_signers(subject)
    (@signers ||= {})[subject.id] ||= begin
      submission = response_for(subject)&.open_submission
      if submission&.pending?
        submission.missing_signatures.flat_map { |question| FormAccess.signer_roles(question, subject) - [ :leader ] }.uniq
      else
        []
      end
    end
  end

  # Where to act for the subject: the response page while a signature is
  # needed (a submitted response is signed there), else the fill-in page.
  def link_for(subject)
    outstanding_signers(subject).any? ? urls.form_response_url(form, subject.id) : urls.edit_form_response_url(form, subject.id)
  end

  # The form's deadline as a date in the site's time zone, or nil.
  def due
    form.closes_at&.in_time_zone(Settings[:time_zone].presence || "UTC")&.to_date
  end

  # The "To do" item for one subject the reader answers for (themselves or a
  # ward called ward_name), under whoever has to act now; nil when the
  # response is complete, the reader may not see it, or nobody the reader
  # answers for can act.
  def to_do(subject, reader:, ward_name: nil)
    response = response_for(subject)
    return if response&.complete?

    access = FormAccess.new(reader, subject, form, in_audience: true, has_response: response.present?)
    return unless access.can_read?

    own = subject.id == reader.id
    # A re-confirmation stays "needs re-confirmation" while it waits, so go
    # by the submission rather than the response's status.
    submission = response&.open_submission
    if submission&.pending?
      submitted_to_do(subject, submission, access: access, own: own, ward_name: ward_name)
    elsif can_act?(subject_access(subject, has_response: response.present?))
      item(subject, subject, start_verb(response), link: fill_in_link(access, subject))
    elsif !own && can_act?(access)
      item(reader, subject, start_verb(response), " for #{ward_name}")
    end
  end

  # The open forms the reader and their wards still owe, as "To do" items
  # (GatherPack::Digests.register_to_do): every week until complete,
  # deadline or not.
  def self.to_dos(reader)
    wards = reader.wards.order(:first_name, :last_name).to_a.reject { |ward| ward.id == reader.id }
    subjects = [ reader ] + wards
    names = ward_names(wards)
    forms = Form.open.where("closes_at IS NULL OR closes_at > ?", Time.current).includes(:form_questions).order(:closes_at, :title)
    forms.flat_map do |form|
      asked = form.audience.where(id: subjects.map(&:id)).ids
      step = new(form)
      subjects.filter_map do |subject|
        step.to_do(subject, reader: reader, ward_name: names[subject.id]) if asked.include?(subject.id)
      end
    end
  end

  # Each ward's first name, or full name where two share a first name.
  # Never blank: a ward with neither goes by the name the app shows for them.
  def self.ward_names(wards)
    full = ->(ward) { ward.display_name.to_s.strip.presence || [ ward.first_name, ward.last_name ].map { |part| part.to_s.strip }.compact_blank.join(" ").presence || ward.identifier_name.to_s }
    first = ->(ward) { ward.first_name.to_s.strip.presence || full.call(ward) }
    counts = wards.map { |ward| first.call(ward).downcase }.tally
    wards.to_h { |ward| [ ward.id, counts[first.call(ward).downcase] > 1 ? full.call(ward) : first.call(ward) ] }
  end

  private

  def response_for(subject)
    @responses ||= {}
    @responses.fetch(subject.id) { @responses[subject.id] = form.response_for(subject) }
  end

  # A submitted response still missing answers or signatures. Answers come
  # first, since changing them clears signatures: the reader fills in what
  # they can (for a ward, on the ward's behalf), else a ward fills in what
  # only they can. Signatures only once no answer is missing: a guardian
  # signs a ward's, the subject their own. Anything else waits on someone
  # else, as the response page says.
  def submitted_to_do(subject, submission, access:, own:, ward_name:)
    reader = access.viewer
    missing = submission.missing_questions
    signers = outstanding_signers(subject)
    edit = urls.edit_form_response_url(form, subject.id)

    if missing.any? { |question| access.question_writable?(question) }
      item(reader, subject, "Fill in ", (" for #{ward_name}" unless own), link: edit)
    elsif !own && missing.any? { |question| subject_access(subject).question_writable?(question) }
      item(subject, subject, "Fill in ", link: fill_in_link(access, subject))
    elsif missing.empty? && !own && signers.include?(:guardian)
      item(reader, subject, "Sign ", " for #{ward_name}")
    elsif missing.empty? && signers.include?(:subject)
      item(subject, subject, "Sign ")
    else
      text = helpers.safe_join([ helpers.content_tag(:strong, form.title), ": waiting for #{waiting_for(submission, access, subject).to_sentence}" ])
      to_do_item(subject, subject, text, link: urls.form_response_url(form, subject.id))
    end
  end

  # What the submission still needs, in the response page's words, naming
  # only questions the reader may see; a hidden one says who answers it.
  def waiting_for(submission, access, subject)
    answers = submission.missing_questions.map do |question|
      access.question_readable?(question) ? "an answer to #{question.label}" : "an answer from #{answerer(question, subject)}"
    end
    answers.uniq + submission.missing_signatures.map { |question| "#{question.signer_waiting_text} on #{question.label}" }
  end

  # A guardian when one of the subject's guardians may give the answer
  # (question and person field levels alike), else a leader.
  def answerer(question, subject)
    @guardians ||= {}
    guardians = @guardians[subject.id] ||= subject.guardians.to_a
    writable = guardians.any? { |guardian| FormAccess.new(guardian, subject, form, in_audience: true, has_response: true).question_writable?(question) }
    writable ? "a guardian" : "a leader"
  end

  # Where the reader goes about a form the subject fills in: the fill-in
  # page when the reader may respond too, else the page they may read (as
  # the Forms tab links).
  def fill_in_link(access, subject)
    access.can_respond? ? urls.edit_form_response_url(form, subject.id) : urls.form_response_url(form, subject.id)
  end

  # Whether the person access is for can fill in and submit the form, as the
  # fill-in page allows: an answer they may write (each question's own level
  # and, for questions that update the profile, the field's), or, on a form
  # with nothing to answer, a signature they may give.
  def can_act?(access)
    return false unless access.can_respond?

    answerable = form.answerable_questions
    return answerable.any? { |question| access.question_writable?(question) } if answerable.any?

    signatures = form.signature_questions
    signatures.empty? || signatures.any? { |question| access.can_sign?(question) }
  end

  # The subject acting for themselves.
  def subject_access(subject, has_response: true)
    FormAccess.new(subject, subject, form, in_audience: true, has_response: has_response)
  end

  # The Forms tab's word for starting: Review for a re-confirmation.
  def start_verb(response)
    response&.needs_reconfirmation? ? "Review " : "Fill in "
  end

  # person has to act, on subject's response.
  def item(person, subject, verb, suffix = nil, link: link_for(subject))
    to_do_item(person, subject, helpers.safe_join([ verb, helpers.content_tag(:strong, form.title), suffix ].compact), link: link)
  end

  def to_do_item(person, subject, text, link: link_for(subject))
    GatherPack::Digests::ToDo.new(person: person, kind: KIND, text: text, due: due, link: link)
  end

  def helpers
    ActionController::Base.helpers
  end

  def urls
    Rails.application.routes.url_helpers
  end
end
