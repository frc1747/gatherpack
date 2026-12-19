# Everyone gets codes for themselves only; the controller never takes a person.
class PhoneClockInCodePolicy < ApplicationPolicy
  def show?
    person.present?
  end

  def create?
    show?
  end

  def scanned?
    show?
  end
end
