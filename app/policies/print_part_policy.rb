# A part is seen and changed by whoever may do that to its request.
class PrintPartPolicy < ApplicationPolicy
  class Scope < ApplicationPolicy::Scope
    def resolve
      scope.where(print_request_id: PrintRequestPolicy::Scope.new(user, PrintRequest).resolve.select(:id))
    end
  end

  def index?
    false
  end

  def show?
    request_policy.show?
  end

  def size?
    show?
  end

  def new?
    create?
  end

  def create?
    request_policy.update?
  end

  def edit?
    update?
  end

  def update?
    request_policy.update?
  end

  def destroy?
    request_policy.update?
  end

  private

  def request_policy
    @request_policy ||= PrintRequestPolicy.new(user, record.print_request)
  end
end
