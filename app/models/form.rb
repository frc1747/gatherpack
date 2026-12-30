# A request for information from a group of people: an audience, a deadline,
# who may answer for each person, who may see the answers, and the questions.
# Each person in the audience (the subject) has at most one FormResponse,
# holding a history of submissions. The team owns the form (its managers
# manage it); the audience comes from the audience rules.
class Form < ApplicationRecord
  has_neat_id :frm
  include CanBeHooked
  has_paper_trail versions: { class_name: "AuditLog" }

  belongs_to :team
  belongs_to :audience_badge, class_name: "Badge", optional: true
  belongs_to :completion_badge, class_name: "Badge", optional: true
  # An event form (a trip permission slip, a "coming Saturday?" poll). Its
  # deadline defaults to the event's start.
  belongs_to :event, optional: true
  belongs_to :created_by, class_name: "Person", optional: true
  has_many :form_questions, -> { order(:position, :created_at) }, dependent: :destroy, inverse_of: :form
  has_many :form_responses, dependent: :destroy
  has_many :form_submissions, through: :form_responses
  has_many :form_reminders, dependent: :destroy
  has_many :form_audience_rules, -> { includes_first }, dependent: :destroy, inverse_of: :form
  has_many :form_badge_grants, dependent: :destroy

  KEY_FORMAT = /\A[a-z][a-z0-9_]*\z/

  enum :status, { draft: 0, open: 1, closed: 2, archived: 3 }, validate: true
  enum :respond_permission, AudienceLevels::LEVEL_VALUES, prefix: :respond, validate: true
  enum :read_permission, AudienceLevels::LEVEL_VALUES, prefix: :read, validate: true
  enum :late_entry, { none: 0, leaders: 1 }, prefix: :late_entry, validate: true
  # Who sees totals without seeing anyone's answers (see #totals_visible_to?).
  enum :totals_visibility, { answers: 0, audience: 1, everyone: 2 }, prefix: :totals, validate: true

  validates :title, presence: true
  validates :key, presence: true, uniqueness: true, format: { with: KEY_FORMAT, message: "must start with a letter and use only lowercase letters, numbers, and underscores" }
  validate :key_unchanged, on: :update
  validate :respond_within_read
  validate :closes_after_opens
  validate :completion_badge_reaches_audience
  validate :completion_badge_grants_nothing, if: -> { completion_badge && will_save_change_to_completion_badge_id? }
  validate :event_within_team

  # Browsers send textarea line breaks as CRLF. Without this, saving the
  # Details tab unchanged would count as a description change.
  normalizes :description, with: ->(text) { text.gsub("\r\n", "\n") }

  before_validation :generate_key, on: :create
  before_validation -> { self.closes_at ||= event.start_time if event }, if: :will_save_change_to_event_id?
  after_update :follow_team_change, if: -> { saved_change_to_team_id? || saved_change_to_event_id? }
  # The description is part of what respondents read and sign.
  after_update_commit -> { content_changed! }, if: :saved_change_to_description?

  scope :visible, -> { where.not(status: :archived) }
  scope :due_to_open, -> { draft.where(opens_at: ..Time.current).where("closes_at IS NULL OR closes_at > ?", Time.current).where(id: FormAudienceRule.effect_include.select(:form_id)) }
  scope :due_to_close, -> { open.where(closes_at: ..Time.current) }

  def self.ransackable_attributes(auth_object = nil)
    [ "title", "key", "status", "closes_at", "updated_at" ]
  end

  def self.ransackable_associations(auth_object = nil)
    []
  end

  # Opens and closes forms whose dates have passed. Run by FormScheduleJob.
  # A form with no include rule asks nobody, so it stays a draft.
  def self.apply_schedule!
    due_to_open.find_each { |form| form.open! if form.openable? }
    due_to_close.find_each(&:closed!)
  end

  def identifier_name
    title
  end

  def identifier_icon
    "file-signature"
  end

  # Badge rules, the badge filter, badge grants, the completion badge, and
  # the form creator badge all wait while Badges are turned off.
  def self.badges_enabled?
    GatherPack::Features.enabled?(:badges)
  end

  # The badge (setting forms_creator_badge, by name) whose holders may create
  # forms, with or without an event, for their own teams and run the forms they created. Only an
  # admin-assigned badge counts.
  def self.creator_badge
    name = Settings[:forms_creator_badge].to_s.strip
    return nil if name.blank? || !badges_enabled?
    Badge.added_by_admin.find_by("LOWER(name) = ?", name.downcase)
  end

  def self.creator?(person)
    badge = creator_badge
    badge.present? && person.present? && BadgeAssignment.exists?(badge: badge, person: person)
  end

  # The teams a form creator may own forms for and ask: teams they belong
  # to (their own and those above) at or below the forms_creator_highest_team
  # setting, plus the teams below their own. With no setting, only their own
  # teams and those below.
  def self.creator_team_ids(person)
    direct = person.teams.ids
    below = direct + Team.where(id: direct).flat_map(&:all_descendant_ids)
    cap = Team.find_by(name: Settings[:forms_creator_highest_team].to_s.strip)
    return below.uniq unless cap

    within = [ cap.id ] + cap.all_descendant_ids
    ((person.all_ancestor_teams.ids + below) & within).uniq
  end

  # The teams a form creator may ask but not own forms for: those named in
  # forms_creator_extra_audience_teams (one name per line) and the teams
  # below them.
  def self.creator_extra_audience_team_ids
    names = Settings[:forms_creator_extra_audience_teams].to_s.lines.map { |line| line.strip.downcase }.compact_blank
    return [] if names.empty?

    named = Team.where("LOWER(teams.name) IN (?)", names).to_a
    (named.map(&:id) + named.flat_map(&:all_descendant_ids)).uniq
  end

  # Badges that give access to people's information: those with person
  # field or form badge grants, and the form creator badge (by name, whether
  # or not Badges are on). None of them can be a completion badge.
  def self.access_badges
    badges = Badge.where(id: PersonFieldBadgeGrant.select(:badge_id)).or(Badge.where(id: FormBadgeGrant.select(:badge_id)))
    name = Settings[:forms_creator_badge].to_s.strip
    name.present? ? badges.or(Badge.where("LOWER(badges.name) = ?", name.downcase)) : badges
  end

  # The badges an admin may choose as this form's completion badge, plus the
  # one it has.
  def completion_badge_choices
    choices = Badge.added_by_admin.where.not(id: Form.access_badges.select(:id))
    choices = choices.or(Badge.where(id: completion_badge_id)) if completion_badge_id
    choices.order(:name)
  end

  # Whether this person runs the form as its creator (holding the creator
  # badge), which makes them a leader for its responses only.
  def run_by_creator?(person)
    person.present? && created_by_id == person.id && Form.creator?(person)
  end

  # Everyone the form asks: everyone an include rule covers, less everyone an
  # exclude rule covers, narrowed to holders of the audience badge when one
  # is set.
  def audience
    badges = Form.badges_enabled?
    rules = form_audience_rules.to_a
    rules = rules.reject(&:target_badge?) unless badges
    included = rules.select(&:effect_include?)
    return Person.none if included.empty?

    people = AudienceLevels.combine(included.map(&:people))
    excluded = rules.select(&:effect_exclude?)
    people = people.where.not(id: AudienceLevels.combine(excluded.map(&:people)).select(:id)) if excluded.any?
    people = people.where(id: BadgeAssignment.where(badge_id: audience_badge_id).select(:person_id)) if audience_badge_id && badges
    people
  end

  def in_audience?(person)
    audience.where(id: person.id).exists?
  end

  # People with a response who are no longer asked (they left the team, or a
  # rule changed). Their responses are kept and stay readable.
  def former_subjects
    Person.where(id: form_responses.select(:subject_id)).where.not(id: audience.select(:id))
  end

  # Everyone the form asks plus everyone with a response.
  def reachable_subjects
    Person.where(id: audience.select(:id)).or(Person.where(id: form_responses.select(:subject_id)))
  end

  # The people whose responses the viewer may see, as one relation. Must
  # agree with FormAccess#can_read? for every subject.
  def readable_subjects_for(viewer)
    return Person.none if viewer.nil?
    return reachable_subjects if viewer.admin? || run_by_creator?(viewer)

    covered = AudienceLevels.combine([ AudienceLevels.people(read_permission, viewer) ] + granted_people(viewer, form_badge_grants))
    covered.where(id: reachable_subjects.select(:id))
  end

  # The people the viewer may fill in a response for, as one relation. Must
  # agree with FormAccess#can_respond?. People no longer asked can only be
  # answered for by their leaders.
  def respondable_subjects_for(viewer)
    return Person.none if viewer.nil?
    return reachable_subjects if viewer.admin? || run_by_creator?(viewer)

    level = AudienceLevels.people(respond_permission, viewer)
    grants = granted_people(viewer, form_badge_grants.select(&:respond?))
    asked = AudienceLevels.combine([ level ] + grants).where(id: audience.select(:id))
    former = AudienceLevels.combine([ level.where(id: viewer.all_managed_people.select(:id)) ] + grants).where(id: former_subjects.select(:id))
    asked.or(Person.where(id: former.select(:id)))
  end

  # Every question key stored in this form's submissions, as an answer or in
  # the copy of the form a submission keeps, including removed questions'.
  def stored_question_keys
    return [] unless persisted?

    submissions = FormSubmission.joins(:form_response).where(form_responses: { form_id: id }).distinct
    answered = submissions.pluck(Arel.sql("jsonb_object_keys(form_submissions.answers)"))
    snapshots = submissions.pluck(Arel.sql("jsonb_array_elements(CASE WHEN jsonb_typeof(form_submissions.content -> 'questions') = 'array' THEN form_submissions.content -> 'questions' ELSE '[]'::jsonb END) ->> 'key'"))
    (answered + snapshots).compact.uniq
  end

  def response_for(subject)
    form_responses.find_by(subject: subject)
  end

  def answerable_questions
    form_questions.select(&:answerable?)
  end

  def signature_questions
    form_questions.select(&:signature?)
  end

  def intent_question
    form_questions.detect(&:intent?)
  end

  # Whether this person may see the form's totals even if they can't see
  # anyone's answers: everyone asked (and their guardians), or everyone
  # signed in, as the form allows. Never for a draft.
  def totals_visible_to?(person)
    return false if person.nil? || draft? || totals_answers?
    return true if totals_everyone?

    asked = audience
    asked.where(id: person.id).exists? || asked.where(id: person.wards.select(:id)).exists?
  end

  # Whether the form may be about this event: the event's team is the owning
  # team, or one below or above it.
  def event_on_branch?(candidate)
    return false unless team && candidate.team_id

    candidate.team_id == team_id || team.all_descendant_ids.include?(candidate.team_id) || team.all_ancestor_ids.include?(candidate.team_id)
  end

  # The questions whose totals can be shared that way: choice, yes/no, and
  # intent questions with no privacy setting of their own and no link to a
  # profile field.
  def shared_totals_questions
    answerable_questions.select do |question|
      question.read_permission.nil? && !question.profile_backed? &&
        (question.intent? || %w[ select multi_select boolean ].include?(question.value_type.data_type))
    end
  end

  # A form asks nobody until it has an include rule.
  def openable?
    form_audience_rules.any? { |rule| rule.effect_include? && (!rule.target_badge? || Form.badges_enabled?) }
  end

  # Whether anyone has submitted answers to this form.
  def answered?
    form_submissions.where.not(submitted_at: nil).exists?
  end

  # Content changes on a form people have already answered start a new
  # content version, so later submissions and signatures record which
  # version they saw. Drafts move to the new version; submissions waiting
  # for signatures go back to draft, and their signatures are revoked,
  # because the text being signed changed. One version covers every change
  # until it's published, which the save that made the change does
  # (#publish_changes!).
  def content_changed!
    return unless persisted? && answered?

    transaction do
      update!(content_version: content_version + 1) if content_version == published_version
      form_submissions.where(status: %i[ draft pending ]).where.not(form_version: content_version).find_each do |submission|
        submission.move_to_version!(content_version)
      end
    end
  end

  def unpublished_changes?
    content_version > published_version
  end

  # The team a new form asks: the narrower of the event's team and the
  # owning team. A Students form for a whole-team event asks Students.
  def default_audience_team
    return team unless event&.team && team

    team.all_descendant_ids.include?(event.team_id) ? event.team : team
  end

  # Whether the audience is still the one rule a new form starts with
  # (FormsController#create), asking the given team.
  def default_audience?(for_team = default_audience_team)
    rules = form_audience_rules.to_a
    rules.one? && rules.first.effect_include? && rules.first.target_team? && rules.first.team_id == for_team&.id
  end

  # Points the default audience rule at another team, if the audience is
  # still the default for one of the old teams. A rule the new team makes
  # invalid (a completion badge limited to the old team) stays as it was.
  def move_default_audience(from:, to:)
    return unless to && from.compact.any? { |old| default_audience?(old) }

    rule = form_audience_rules.first
    rule.update(team: to) unless rule.team_id == to.id
    form_audience_rules.reset
  end

  # Publishes a content change the last save started, if there is one, and
  # says whether it did.
  def publish_changes!(reconfirm:)
    return false unless unpublished_changes?

    publish!(reconfirm: reconfirm)
    true
  end

  # Accepts the current content version. With reconfirm, responses whose
  # active submission is on an earlier version need re-confirmation; their
  # answers stay in effect until a new submission replaces them.
  def publish!(reconfirm:)
    transaction do
      update!(published_version: content_version, reconfirm_from_version: reconfirm ? content_version : reconfirm_from_version)
      form_responses.includes(:active_submission).find_each(&:sync_status!) if reconfirm
    end
  end

  # Responses whose active submission has an "updates profile" answer for
  # this field, which may now differ from the profile.
  def self.resync_profile_field!(person, field)
    FormResponse.where(subject: person, form_id: FormQuestion.update_profile.where(person_field: field).select(:form_id))
      .where.not(active_submission_id: nil).find_each(&:sync_status!)
  end

  # Copies the settings and questions, not the responses, as a new draft.
  # The badge grants and completion badge are admin-only settings, so the
  # copy keeps them only when an admin makes it, and then only those still
  # allowed: a completion badge only admins assign and that gives no access,
  # and grants that are in effect (Badge#grant_effective?) to a badge that
  # isn't a completion badge.
  def duplicate!(title:, key: nil, created_by: nil)
    badges = created_by&.admin?
    transaction do
      copy = dup
      badge = completion_badge if badges && completion_badge&.added_by_admin? && !Form.access_badges.exists?(id: completion_badge.id)
      copy.assign_attributes(title: title, key: key, status: :draft, content_version: 1, published_version: 1, reconfirm_from_version: 1,
        completion_badge: badge, created_by: created_by, opens_at: nil, closes_at: nil)
      copy.save!
      # A question about an event that was deleted has nothing to ask.
      form_questions.reject { |question| question.event_choice? && question.event.nil? }.each do |question|
        copy.form_questions.create!(question.attributes.except("id", "form_id", "created_at", "updated_at"))
      end
      form_audience_rules.each do |rule|
        copy.form_audience_rules.create!(rule.attributes.slice("effect", "target_type", "team_id", "badge_id", "person_id", "include_managers", "checklist_id", "checklist_match"))
      end
      if badges
        completion_badge_ids = Form.where.not(completion_badge_id: nil).select(:completion_badge_id)
        form_badge_grants.where.not(badge_id: completion_badge_ids).includes(:badge).select { |grant| grant.badge.grant_effective? }.each do |grant|
          copy.form_badge_grants.create!(badge_id: grant.badge_id, access: grant.access)
        end
      end
      copy
    end
  end

  # Whether a copy (#duplicate!) left off any of this form's badge grants or
  # its completion badge.
  def badge_settings_left_off?(copy)
    (completion_badge_id.present? && copy.completion_badge_id.nil?) || form_badge_grants.count > copy.form_badge_grants.count
  end

  private

  # The people covered by the grants whose badges the viewer holds.
  def granted_people(viewer, grants)
    return [] unless Form.badges_enabled?

    badge_ids = viewer.badge_ids
    grants.select { |grant| badge_ids.include?(grant.badge_id) }.map(&:covered_people)
  end

  # Moving a form to another team (or event) moves who is asked along with
  # it, unless the audience was changed by hand: then it's left alone.
  def follow_team_change
    old_event = Event.find_by(id: event_id_before_last_save)
    move_default_audience(from: [ Team.find_by(id: team_id_before_last_save), old_event&.team ], to: default_audience_team)
  end

  def generate_key
    return if key.present? || title.blank?

    base = title.delete("'’").parameterize(separator: "_").gsub(/[^a-z0-9]+/, "_").sub(/\A[^a-z]+/, "").delete_suffix("_").presence || "form"
    candidate = base
    suffix = 1
    candidate = "#{base}_#{suffix += 1}" while Form.exists?(key: candidate)
    self.key = candidate
  end

  def key_unchanged
    errors.add(:key, "can't be changed once created") if will_save_change_to_key?
  end

  # As with person fields, answering can't reach further than seeing.
  def respond_within_read
    return unless respond_permission && read_permission

    errors.add(:respond_permission, "can't include people who can't see the answers") unless AudienceLevels.within?(respond_permission, read_permission)
  end

  def closes_after_opens
    errors.add(:closes_at, "must be after the opening time") if opens_at && closes_at && closes_at <= opens_at
  end

  # The event and the owning team are on one branch: the event's team is the
  # owning team, a team below it, or a team above it (a whole-team event
  # with a form for one part of it).
  def event_within_team
    return unless event && team

    if event.team.nil?
      errors.add(:event, "must belong to a team")
    elsif !event_on_branch?(event)
      errors.add(:event, "belongs to #{event.team.name}, which isn't #{team.name} or a team above or below it")
    end
  end

  def completion_badge_grants_nothing
    errors.add(:completion_badge, "can't be a badge that gives access to people's information") if Form.access_badges.exists?(id: completion_badge.id)
  end

  # Only admins assign the badge, and a team badge can only be held by
  # members of its team, so everyone the include rules cover must be in it.
  def completion_badge_reaches_audience
    return unless completion_badge

    errors.add(:completion_badge, "must be one only admins can assign") unless completion_badge.added_by_admin?
    return unless completion_badge.team
    rule = form_audience_rules.detect { |candidate| candidate.effect_include? && !candidate.within_team?(completion_badge.team) }
    errors.add(:completion_badge, "belongs to #{completion_badge.team.name}, but the form also asks #{rule.description.delete_prefix("Include ")}") if rule
  end
end
