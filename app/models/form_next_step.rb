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
    urls = Rails.application.routes.url_helpers
    outstanding_signers(subject).any? ? urls.form_response_url(form, subject.id) : urls.edit_form_response_url(form, subject.id)
  end

  # The form's deadline as a date in the site's time zone, or nil.
  def due
    form.closes_at&.in_time_zone(Settings[:time_zone].presence || "UTC")&.to_date
  end

  # The "To do" item for one subject the reader answers for (themselves or a
  # ward called ward_name), under whoever has to act now; nil when the
  # response is complete or nobody the reader answers for can act.
  def to_do(subject, reader:, ward_name: nil)
    response = response_for(subject)
    return if response&.complete?

    own = subject.id == reader.id
    if response&.waiting?
      waiting_to_do(subject, response, reader: reader, own: own, ward_name: ward_name)
    elsif subject_acts?(subject)
      item(subject, subject, "Fill in ")
    elsif guardians_respond? && !own
      item(reader, subject, "Fill in ", " for #{ward_name}")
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
  def self.ward_names(wards)
    first = ->(ward) { ward.first_name.to_s.strip.presence || ward.display_name }
    counts = wards.map { |ward| first.call(ward).downcase }.tally
    wards.to_h { |ward| [ ward.id, counts[first.call(ward).downcase] > 1 ? ward.display_name : first.call(ward) ] }
  end

  private

  def response_for(subject)
    @responses ||= {}
    @responses.fetch(subject.id) { @responses[subject.id] = form.response_for(subject) }
  end

  # A submitted response: the guardian signs a ward's for them, the subject
  # signs their own, and otherwise it's waiting on someone else (a leader, a
  # paper signature, or an answer only they can give).
  def waiting_to_do(subject, response, reader:, own:, ward_name:)
    signers = outstanding_signers(subject)
    if !own && signers.include?(:guardian)
      item(reader, subject, "Sign ", " for #{ward_name}")
    elsif signers.include?(:subject)
      item(subject, subject, "Sign ")
    else
      # Seen on the response page, which says what it's waiting for.
      waiting = response.open_submission.waiting_for.to_sentence
      text = helpers.safe_join([ helpers.content_tag(:strong, form.title), ": waiting for #{waiting}" ])
      to_do_item(subject, subject, text, link: Rails.application.routes.url_helpers.form_response_url(form, subject.id))
    end
  end

  # person has to act, on subject's response.
  def item(person, subject, verb, suffix = nil)
    to_do_item(person, subject, helpers.safe_join([ verb, helpers.content_tag(:strong, form.title), suffix ].compact))
  end

  def to_do_item(person, subject, text, link: link_for(subject))
    GatherPack::Digests::ToDo.new(person: person, kind: KIND, text: text, due: due, link: link)
  end

  def helpers
    ActionController::Base.helpers
  end
end
