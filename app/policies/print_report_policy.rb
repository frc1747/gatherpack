# The filament report: managers of the print queue and admins.
class PrintReportPolicy < ApplicationPolicy
  def index?
    show?
  end

  def show?
    PrintQueue::Access.for(user&.person).manages?
  end

  def new?
    false
  end

  def create?
    false
  end

  def edit?
    false
  end

  def update?
    false
  end

  def destroy?
    false
  end
end
