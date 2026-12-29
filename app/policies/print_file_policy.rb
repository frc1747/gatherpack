# A part's file is downloaded by whoever may see its request, and added or
# replaced by whoever may change it.
class PrintFilePolicy < ApplicationPolicy
  class Scope < ApplicationPolicy::Scope
    def resolve
      scope.where(print_part_id: PrintPartPolicy::Scope.new(user, PrintPart).resolve.select(:id))
    end
  end

  def index?
    false
  end

  def show?
    request_policy.show?
  end

  def new?
    create?
  end

  def create?
    request_policy.update?
  end

  def edit?
    false
  end

  # A file is never changed, only replaced by a new version.
  def update?
    false
  end

  def replace?
    request_policy.update?
  end

  # An extra file, or any file on a draft.
  def destroy?
    request_policy.update? && (record.kind_extra? || record.print_part.print_request.draft?)
  end

  private

  def request_policy
    @request_policy ||= PrintRequestPolicy.new(user, record.print_part.print_request)
  end
end
