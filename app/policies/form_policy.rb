class FormPolicy < ApplicationPolicy
  # Everyone has "My forms".
  def index?
    true
  end

  # The status page and results: people who manage the form, and anyone who
  # can read responses beyond their own and their wards' (a teammates read
  # level, for example).
  def show?
    # A login with no person reads results only as an admin.
    return user.admin if person.nil?
    manage? || record.readable_subjects_for(person).where.not(id: own_subject_ids).exists?
  end

  def results?
    show?
  end

  # The form's own link (/forms/:id) opens for any signed-in login: it shows
  # results, their response, a chooser or "This form isn't for you.", as
  # FormsController#show decides. (#open? is the Open action.)
  def link?
    user.present?
  end

  # Also people the form shares its totals with, without the answers.
  def tally?
    show? || record.totals_visible_to?(person)
  end

  # The printable list page picks its form itself, among those the viewer can
  # show.
  def print_list?
    true
  end

  def new?
    user.admin || person.all_managed_teams.exists? || Form.creator?(person)
  end

  # Team managers create forms for their teams. Form creators (the creator
  # badge) create forms, with or without an event, for teams they belong to,
  # up to the highest team the settings allow. A chosen event must be one of
  # the owning team's branch (Form#event_within_team).
  def create?
    return true if team_manager?
    Form.creator?(person) && member_team_ids.include?(record.team_id)
  end

  def update?
    manage?
  end

  def destroy?
    (user.admin || creator_only?) && !record.form_submissions.where.not(submitted_at: nil).exists?
  end

  %i[ open? close? archive? duplicate? reminder? remind? preview? publish? audience? ].each { |action| alias_method action, :update? }

  # Completion badges and badge grants widen access or status: admins only.
  def manage_badges?
    user.admin
  end

  # Who a form asks and who may answer for them decide who gets its
  # completion badge, so once it has one only admins change them.
  def change_audience?
    manage? && !audience_locked?
  end

  def audience_locked?
    !user.admin && record.completion_badge_id_in_database.present?
  end

  # Admins, managers of the form's team or a team above it, and the form's
  # creator while they hold the creator badge.
  def manage?
    team_manager? || record.run_by_creator?(person)
  end

  # Runs this form only as its creator: limited to their own teams, with no
  # signatures or questions linked to profile fields.
  def creator_only?
    !team_manager? && record.run_by_creator?(person)
  end

  # Teams a form can belong to, for the settings form.
  def assignable_teams
    return Team.all if user.admin
    return person.all_managed_teams unless Form.creator?(person)
    Team.where(id: person.all_managed_teams.ids + member_team_ids)
  end

  # Teams the audience tab can ask: the same list FormAudienceRulePolicy
  # checks. Admins any team; others the teams they manage, plus, as the
  # form's creator, their creator teams and the extra teams the settings
  # allow (ask only, never own).
  def audience_teams
    return Team.order(:name) if user.admin

    ids = person.all_managed_teams.ids
    ids += member_team_ids + Form.creator_extra_audience_team_ids if record.run_by_creator?(person)
    Team.where(id: ids).order(:name)
  end

  private

  def team_manager?
    user.admin || (record.respond_to?(:team_id) && record.team_id.present? && person.all_managed_teams.where(id: record.team_id).exists?)
  end

  # The teams a form creator may use (Form.creator_team_ids).
  def member_team_ids
    @member_team_ids ||= Form.creator_team_ids(person)
  end

  def own_subject_ids
    [ person.id ] + person.wards.ids
  end

  class Scope < ApplicationPolicy::Scope
    # The forms the user manages, and those they run as their creator.
    def resolve
      return scope.all if user.admin

      managed = scope.where(team_id: person.all_managed_teams.select(:id))
      Form.creator?(person) ? managed.or(scope.where(created_by_id: person.id)) : managed
    end
  end
end
