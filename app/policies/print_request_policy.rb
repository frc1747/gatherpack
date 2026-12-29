# Who sees and does what on a 3D print request (PrintQueue::Access). Drafts
# are their requester's alone. What a request's state allows is checked
# again, under its lock, by PrintQueue::Actions.
class PrintRequestPolicy < ApplicationPolicy
  class Scope < ApplicationPolicy::Scope
    def resolve
      return scope.none if user&.person.nil?

      access = PrintQueue::Access.for(person)
      own = scope.where(requested_by_id: person.id)
      others = scope.where.not(status: :draft)
      others = others.where(id: access.held_request_ids.to_a) unless access.sees_all?
      own.or(others)
    end
  end

  # Someone who can't ask any more still finds their own requests.
  def index?
    access.may_ask? || PrintRequest.exists?(requested_by_id: person&.id)
  end

  def show?
    access.sees?(record)
  end

  def new?
    create?
  end

  def create?
    access.may_ask?
  end

  def edit?
    update?
  end

  def update?
    access.can_edit?(record)
  end

  # Only a draft can be deleted; anything else is cancelled.
  def destroy?
    requester? && record.draft?
  end

  def submit?
    requester? && record.draft? && access.may_ask?
  end

  def resubmit?
    requester? && record.changes_requested? && access.may_ask?
  end

  def cancel?
    requester? && (record.open? || record.changes_requested?) && !record.everything_ready?
  end

  def take?
    access.prints? && record.open?
  end

  def ask_for_changes?
    (access.prints? || access.manages?) && record.open?
  end

  def decline?
    access.manages? && (record.open? || record.changes_requested?)
  end

  def do_first?
    access.manages? && (record.open? || record.changes_requested?)
  end

  def keep_files?
    requester? || (access.manages? && !record.draft?)
  end

  def comment?
    show? && !record.draft?
  end

  def follow?
    comment? && !requester?
  end

  def unfollow?
    record.followed_by?(person)
  end

  def duplicate?
    show? && access.may_ask?
  end

  def download_all?
    show?
  end

  # Says they got a print, or reports a problem with one.
  def receive?
    access.receives?(record)
  end

  def person
    user&.person
  end

  private

  def access
    @access ||= PrintQueue::Access.for(person)
  end

  def requester?
    access.requester?(record)
  end
end
