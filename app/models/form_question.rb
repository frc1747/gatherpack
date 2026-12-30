# One item on a form. Inputs are answered; headings and statements are only
# shown. An input either has its own type (form only) or takes its type from
# a person field, in which case it's filled in from the profile (prefill) or
# also saves the answer to the profile when a submission becomes active
# (update_profile). Every answer is kept on the submission either way.
# Acknowledgments are yes/no answers that must be ticked when required.
# Signatures aren't answers: they're FormSignature rows, given after
# submitting, by the person `signer` names.
# Event questions ask Yes or No about one calendar event, and show its name,
# time and place (FormEventDetails). A form can have one for each event.
class FormQuestion < ApplicationRecord
  has_neat_id :frmq
  include FieldValueType
  has_paper_trail versions: { class_name: "AuditLog" }

  belongs_to :form, inverse_of: :form_questions
  belongs_to :person_field, optional: true
  belongs_to :event, optional: true

  KEY_FORMAT = /\A[a-z][a-z0-9_]*\z/

  # Changing any of these on an answered form changes what respondents see
  # and sign, so it starts a new form content version (Form#content_changed!).
  CONTENT_ATTRIBUTES = %w[ kind label body data_type options person_field_id profile_mode required signer event_id ].freeze

  # An intent question ("Are you coming?") is a planning count, never
  # attendance: answers never create or change a check-in.
  INTENT_CHOICES = %w[ Yes Maybe No ].freeze
  # An event question's answers are the same kind of planning count.
  EVENT_CHOICES = %w[ Yes No ].freeze

  enum :kind, { input: 0, heading: 1, statement: 2, acknowledgment: 3, signature: 4, intent: 5, event_choice: 6 }, validate: true
  enum :profile_mode, { prefill: 0, update_profile: 1 }, validate: { allow_nil: true }
  enum :read_permission, AudienceLevels::LEVEL_VALUES, prefix: :read, validate: { allow_nil: true }
  enum :write_permission, AudienceLevels::LEVEL_VALUES, prefix: :write, validate: { allow_nil: true }
  enum :signer, { subject: 0, guardian: 1, guardian_if_minor: 2, leader: 3 }, prefix: :signed_by, validate: { allow_nil: true }

  validates :label, presence: true, if: -> { answerable? || signature? }
  validates :signer, presence: true, if: :signature?
  validates :body, presence: true, if: -> { statement? || (heading? && label.blank?) }
  validates :key, presence: true, uniqueness: { scope: :form_id }, format: { with: KEY_FORMAT, message: "must start with a letter and use only lowercase letters, numbers, and underscores" }
  validate :key_unchanged, on: :update
  validate :key_not_used_before, on: :create
  validate :answer_terms_unchanged, on: :update
  validate :profile_link_makes_sense
  validate :levels_within_form
  validate :signer_can_see_form
  validate :one_intent_per_form, if: :intent?
  validate :event_fits_form, if: -> { event_choice? && (new_record? || will_save_change_to_event_id? || will_save_change_to_kind?) }

  # Browsers send textarea line breaks as CRLF; see Form.
  normalizes :label, :body, with: ->(text) { text.gsub("\r\n", "\n") }

  before_validation -> { self.label = "Going to #{event.name}?" if event_choice? && label.blank? && event }
  before_validation :generate_key, on: :create
  before_validation :clear_unused_attributes

  # One callback: Rails keeps only the last of several *_commit callbacks
  # naming the same method.
  after_commit :note_content_change

  def self.ransackable_attributes(auth_object = nil)
    [ "label", "key", "updated_at" ]
  end

  def identifier_name
    "#{form&.title} / #{label.presence || key}"
  end

  def answerable?
    input? || acknowledgment? || intent? || event_choice?
  end

  # Whether it asks if someone is coming to an event.
  def asks_coming?
    intent? || event_choice?
  end

  # The event's name, time and place as they are now, or nil (not an event
  # question, or its event was deleted).
  def event_details
    FormEventDetails.for(event) if event_choice?
  end

  def profile_backed?
    person_field_id.present?
  end

  def form_only?
    !profile_backed?
  end

  # Whether any of the form's submissions (drafts included) has an answer
  # stored under this question's key.
  def answered?
    form.present? && form.persisted? && form.form_submissions.where("form_submissions.answers ? :key", key: key_in_database || key).exists?
  end

  # Who signs, in words: "a guardian", "the person themselves".
  def signer_description
    {
      "subject" => "the person themselves", "guardian" => "a guardian",
      "guardian_if_minor" => "a guardian (or the person themselves once their birthday shows they're of age)", "leader" => "a leader, recording a paper signature"
    }[signer]
  end

  # The signature still needed, as a short noun for "Waiting for …": "a
  # guardian's signature", "a leader's signature (paper)".
  def signer_waiting_text
    {
      "subject" => "the person's own signature", "guardian" => "a guardian's signature",
      "guardian_if_minor" => "a guardian's signature (or the person's own once of age)", "leader" => "a leader's signature (paper)"
    }[signer]
  end

  # What a signature or submission covers of this question.
  def content_snapshot
    snapshot = { "key" => key, "kind" => kind, "label" => label, "body" => body, "required" => required? }
    snapshot["signer"] = signer if signature?
    snapshot["event"] = event_details&.snapshot if event_choice?
    if input? || asks_coming?
      snapshot["type"] = value_type.data_type
      snapshot["choices"] = value_type.choice_list if %w[ select multi_select ].include?(value_type.data_type)
      snapshot["person_field"] = person_field.key if profile_backed?
      snapshot["profile_mode"] = profile_mode if profile_backed?
    end
    snapshot.compact
  end

  # The type definition answers follow: the person field's, or the question's
  # own.
  def value_type
    profile_backed? ? person_field : self
  end

  def effective_read_permission
    read_permission || form.read_permission
  end

  def effective_write_permission
    write_permission || form.respond_permission
  end

  # Stored answer (a JSON value in the submission's answers) -> Ruby value.
  def cast_answer(stored)
    value_type.cast(stored.nil? ? nil : stored.to_json)
  end

  # Ruby value -> stored answer. nil means "no answer".
  def store_answer(value)
    serialized = value_type.serialize(value)
    serialized && JSON.parse(serialized)
  end

  def normalize_answer(input, current: nil)
    value_type.normalize(input, current: current)
  end

  # Whether a stored answer counts as no answer. An unticked yes/no is stored
  # as no answer, so a required one must be ticked.
  def blank_answer?(stored)
    stored.nil? || stored == [] || stored == ""
  end

  # Swaps this question with its neighbour.
  def move(direction)
    siblings = form.form_questions.to_a
    index = siblings.index(self)
    other = direction.to_s == "up" ? index - 1 : index + 1
    return if other.negative? || other >= siblings.size

    siblings[index], siblings[other] = siblings[other], siblings[index]
    transaction do
      siblings.each_with_index { |question, position| question.update!(position: position) if question.position != position }
    end
  end

  private

  def generate_key
    return if key.present?

    source = label.presence || body.to_s.truncate(30, omission: "").presence || kind
    base = source.delete("'’").parameterize(separator: "_").gsub(/[^a-z0-9]+/, "_").sub(/\A[^a-z]+/, "").delete_suffix("_").presence || "question"
    taken = form ? form.form_questions.where.not(id: id).pluck(:key) + form.stored_question_keys : []
    candidate = base
    suffix = 1
    candidate = "#{base}_#{suffix += 1}" while taken.include?(candidate)
    self.key = candidate
  end

  def clear_unused_attributes
    self.signer = nil unless signature?
    if signature?
      # Signatures are always required, and who signs comes from `signer`.
      self.required = true
      self.read_permission = nil
      self.write_permission = nil
    end
    unless input?
      self.person_field_id = nil
      self.profile_mode = nil
    end
    self.profile_mode = nil if person_field_id.blank?
    self.data_type = "boolean" if acknowledgment?
    if intent?
      self.data_type = "select"
      self.options = { "choices" => INTENT_CHOICES }
    end
    if event_choice?
      self.data_type = "select"
      self.options = { "choices" => EVENT_CHOICES }
    else
      self.event_id = nil
    end
    # Profile-backed questions take their type from the person field.
    self.options = {} if profile_backed? || !(input? || asks_coming?)
    self.read_permission = nil if heading? || statement?
    self.write_permission = nil if heading? || statement?
  end

  # FieldValueType checks choices for select types; profile-backed and
  # display-only questions have none of their own.
  def options_make_sense
    super if input? && form_only?
  end

  # Without this the signature could never be given: signers must be able
  # to see the response they sign.
  def signer_can_see_form
    return unless signature? && signer && form&.read_permission

    component = { "subject" => :subject, "guardian" => :guardian, "guardian_if_minor" => :guardian, "leader" => :leaders }.fetch(signer)
    return if AudienceLevels.reaches?(form.read_permission, component) && (signer != "guardian_if_minor" || AudienceLevels.reaches?(form.read_permission, :subject))

    errors.add(:signer, "can't see this form's responses; change who can see them first")
  end

  def one_intent_per_form
    others = form ? form.form_questions.reject { |question| question.equal?(self) || question.id == id } : []
    errors.add(:kind, "can only be used once per form: this form already asks whether people are coming") if others.any?(&:intent?)
  end

  # The event is one the form's own event could be (Form#event_on_branch?),
  # and each event is asked about once.
  def event_fits_form
    return errors.add(:event, "can't be blank") if event.nil?
    return unless form&.team

    if !form.event_on_branch?(event)
      errors.add(:event, "must belong to #{form.team.name} or a team above or below it")
    elsif form.form_questions.any? { |question| !question.equal?(self) && question.id != id && question.event_choice? && question.event_id == event_id }
      errors.add(:event, "already has a question on this form")
    end
  end

  def note_content_change
    return if destroyed_by_association
    return unless destroyed? || previously_new_record? || (saved_changes.keys & CONTENT_ATTRIBUTES).any?

    form&.content_changed!
  end

  def key_unchanged
    errors.add(:key, "can't be changed once created") if will_save_change_to_key?
  end

  # Answers are stored by key, so a new question can't take over the
  # answers a removed one left in earlier submissions.
  def key_not_used_before
    return unless form && key.present? && form.stored_question_keys.include?(key)
    return if form.form_questions.any? { |question| !question.equal?(self) && question.key == key }

    errors.add(:key, "was used by a removed question on this form; choose another")
  end

  # Answers already given follow the question's kind, type and profile
  # field (whose read level protects them) or event, so none of these change once
  # there are any. Changing the kind would also clear the profile field.
  def answer_terms_unchanged
    changed = %w[ kind data_type person_field_id event_id ].select { |attribute| will_save_change_to_attribute?(attribute) }
    return if changed.empty? || !answered?

    changed.each { |attribute| errors.add(attribute.to_sym, "can't be changed once the question has answers") }
  end

  def profile_link_makes_sense
    return unless profile_backed?

    errors.add(:profile_mode, "can't be blank") if profile_mode.nil?
    errors.add(:person_field, "is archived") if person_field.archived?
    errors.add(:person_field, "is managed by account settings and can't be updated from a form") if update_profile? && person_field.system_read_only?
  end

  # A question can be more private than its form, never more public; and
  # writing can't reach further than reading or than the form's respond level.
  def levels_within_form
    return unless form&.read_permission && form&.respond_permission

    if read_permission && !AudienceLevels.within?(read_permission, form.read_permission)
      errors.add(:read_permission, "can't include people who can't see the form's answers")
    end
    if write_permission && !AudienceLevels.within?(write_permission, effective_read_permission)
      errors.add(:write_permission, "can't include people who can't see this question")
    end
    if write_permission && !AudienceLevels.within?(write_permission, form.respond_permission)
      errors.add(:write_permission, "can't include people who can't answer the form")
    end
  end
end
