class BadgeAssignmentPolicy < ApplicationPolicy
  # Holders are listed like on the badge's page: only the people the user may
  # see. Those who manage a badge (as in BadgePolicy#update?) see all of its
  # holders, so they can still take it from someone who has left the team.
  class Scope < ApplicationPolicy::Scope
    def resolve
      return scope.all if user.admin?

      managed_badges = Badge.where(team: person.all_managed_teams, permission: BadgePolicy::MANAGED_PERMISSIONS)
      scope.where(person: PersonPolicy::Scope.new(user, Person).resolve).or(scope.where(badge: managed_badges))
    end
  end

  # Anyone who may see the badge sees who holds it. The record is the badge
  # when listing.
  def index?
    BadgePolicy.new(user, badge).show?
  end

  def show?
    index? && Scope.new(user, BadgeAssignment).resolve.exists?(record.id)
  end

  # Whether there is anyone the user may give this badge to, themselves
  # included.
  def new?
    return false if badge.nil?

    gives_badge_to?(person) || manages_others? || gives_to_managed_people?
  end

  def create?
    gives_badge_to?(record.person)
  end

  # Checked with the current holder and again with the new one assigned.
  # Moving an assignment first takes it from its holder, so that check is
  # destroy?'s; the new holder must be one the user may give the badge to.
  def update?
    record.will_save_change_to_person_id? ? gives_badge_to?(record.person) : destroy?
  end

  def edit?
    update?
  end

  # Holders drop their own badge as its kind allows, whether or not they may
  # still take it.
  def destroy?
    gives_badge_to?(record.person, removing: true)
  end

  # Whether the badges_managers_only setting keeps the user from giving
  # themselves a badge.
  def self_giving_off?
    Settings[:badges_managers_only] && !user.admin?
  end

  private

  def badge
    record.is_a?(Badge) ? record : record.badge
  end

  # Who may give this badge to holder, or take it away again. Those who may
  # manage the badge give it to anyone the badge allows (the model checks that
  # a team badge's holder is on its team); otherwise it depends on the kind.
  # With the badges_managers_only setting on, only admins give a badge to
  # themselves; dropping one's own stays as it was.
  def gives_badge_to?(holder, removing: false)
    return false if holder.nil? || badge.nil?
    return false if holder == person && !removing && self_giving_off?
    return true if manages_badge?

    case badge.permission
    when "added_by_admin"
      false # admins only
    when "added_by_manager"
      false # admins and the managers of the badge's team only
    when "added_by_admin_or_self"
      holder == person # anyone, for themselves
    when "added_by_manager_or_self"
      holder == person || (badge.team.nil? && manages?(holder)) # anyone for themselves; without a team, managers also for the people they manage
    when "has_account"
      holder == person # anyone signed in, for themselves
    when "added_by_current_member"
      holder == person && person.all_teams.include?(badge.team) # members of the badge's team, for themselves
    else
      false
    end
  end

  def manages_badge?
    BadgePolicy.new(user, badge).update?
  end

  # Whether the user manages the badge and its team has someone besides them.
  def manages_others?
    manages_badge? && (user.admin? || badge.team.all_people.where.not(id: person.id).exists?)
  end

  # A manager who can't take a team-less "added by manager or self" badge may
  # still have other people to give it to.
  def gives_to_managed_people?
    return false unless badge.added_by_manager_or_self? && badge.team.nil?

    person&.all_managed_people&.any? { |other| other != person && manages?(other) } || false
  end
end
