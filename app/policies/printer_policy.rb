# 3D printers are the print team's: everyone on it sees them all and looks
# after their own, and managers look after every one. Whose a printer is
# isn't shown to anyone else.
class PrinterPolicy < ApplicationPolicy
  class Scope < ApplicationPolicy::Scope
    def resolve
      access = PrintQueue::Access.for(user&.person)
      access.prints? || access.manages? ? scope.all : scope.none
    end
  end

  def index?
    access.prints? || access.manages?
  end

  def show?
    index?
  end

  def new?
    index?
  end

  def create?
    looks_after?
  end

  def edit?
    update?
  end

  def update?
    looks_after?
  end

  def destroy?
    looks_after?
  end

  # Choosing whose it is: the group's, or someone else's.
  def set_owner?
    access.manages?
  end

  def person
    user&.person
  end

  private

  def access
    @access ||= PrintQueue::Access.for(person)
  end

  # A saved printer counts as whoever's it was, so changing the owner in
  # memory doesn't let anyone in.
  def looks_after?
    access.manages? || (access.prints? && [ record.owner_id, record.owner_id_in_database || record.owner_id ].all?(person.id))
  end
end
