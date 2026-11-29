class RelationshipPolicy < ApplicationPolicy
  class Scope < ApplicationPolicy::Scope
    def resolve
      if user.admin
        scope.all
      else
        people = (person.all_teams.map(&:person_ids).flatten << person.id).uniq
        scope.where(parent_id: people).and(scope.where(child_id: people))
          .or(scope.where(parent_id: person.id).or(scope.where(child_id: person.id)))
          .distinct
      end
    end
  end

  def new?
    true
  end

  def create?
    true
  end

  # Decides whether the relationships page offers to reverse one; reversing it
  # is reverse?.
  def update?
    true
  end

  # A minor guardianship can only be removed by an admin or a manager of the
  # child other than the child, so a child can't cut off their guardian, and
  # managing the guardian alone doesn't reach someone else's child. Either side
  # can remove a consented one, since the child side granted it.
  def destroy?
    return true if user.admin?

    participant = record.parent == person || record.child == person
    case record.relationship_type.guardianship
    when "minor" then record.child != person && manages_person?(record.child)
    when "consented" then participant || manages_person?(record.child) || manages_person?(record.parent)
    else participant
    end
  end

  alias_method :reverse?, :destroy?
end
