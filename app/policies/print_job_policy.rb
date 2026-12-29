# Prints (PrintQueue::Access). Each step is by the person who has the
# print; managers can also drop one off or put it back in the queue; the
# requester and followers say they got it or report a problem. Someone who has left the
# print team keeps the prints they still have in hand.
class PrintJobPolicy < ApplicationPolicy
  class Scope < ApplicationPolicy::Scope
    def resolve
      scope.where(print_part_id: PrintPartPolicy::Scope.new(user, PrintPart).resolve.select(:id))
    end
  end

  # The To print page.
  def index?
    access.prints? || access.manages? || access.held_request_ids.any?
  end

  def show?
    access.sees?(record.print_part.print_request)
  end

  def new?
    create?
  end

  # Taking parts to print.
  def create?
    access.prints?
  end

  def edit?
    false
  end

  # A print only changes through the steps below.
  def update?
    false
  end

  def destroy?
    false
  end

  def start?
    holder? && record.taken?
  end

  def printed?
    holder? && (record.taken? || record.printing?)
  end

  def drop_off?
    (holder? || access.manages?) && record.printed?
  end

  def expected?
    holder? && record.in_hand?
  end

  def give_back?
    return access.manages? if record.printed?

    (holder? || access.manages?) && (record.taken? || record.printing?)
  end

  def collect?
    access.receives?(record.print_part.print_request) && record.ready?
  end

  def problem?
    print_request = record.print_part.print_request
    access.receives?(print_request) && (record.ready? || record.collected?) && !print_request.declined? && !print_request.cancelled?
  end

  def person
    user&.person
  end

  private

  def access
    @access ||= PrintQueue::Access.for(person)
  end

  def holder?
    access.holds?(record)
  end
end
