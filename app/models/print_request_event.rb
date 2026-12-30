# One entry in a 3D print request's timeline: who did what, to which part or
# print, what changed and the comment. Written by PrintQueue::Actions in the
# same transaction as the change. Entries are never edited or deleted, by
# anyone.
#
# One action on a request writes one entry, however many prints it covers.
# field_changes holds, besides [before, after] pairs by field name:
#
#   "prints"  [{ "id", "part", "quantity" }] the prints it covers or, for a
#             change to the request or a part, those it affects
#
# print_job and print_part are set when it covers just one. No actor means
# the site did it.
#
# Not a hook target: the print_requests and print_jobs events cover the
# same changes.
class PrintRequestEvent < ApplicationRecord
  has_neat_id :prev

  belongs_to :print_request, inverse_of: :events
  belongs_to :print_part, optional: true
  belongs_to :print_job, optional: true
  belongs_to :actor, class_name: "Person", optional: true

  ACTIONS = %w[
    submitted edited file_added file_replaced file_removed taken started printed dropped_off handed_over given_back
    expected_changed collected problem changes_requested declined cancelled commented followed unfollowed
    do_first files_kept done
  ].freeze

  validates :action, inclusion: { in: ACTIONS }
  validates :comment, length: { maximum: 5000 }

  before_destroy { raise ActiveRecord::ReadOnlyRecord, "Timeline entries can't be deleted" }
  after_create_commit { PrintQueue.event_logged(self) }

  def readonly?
    persisted? || super
  end

  # delete skips callbacks and the readonly check, so refuse it here too.
  def delete
    raise ActiveRecord::ReadOnlyRecord, "Timeline entries can't be deleted"
  end

  # A request sent again after changes were asked for.
  def sent_again?
    action == "submitted" && field_changes.dig("status", 0) == "changes_requested"
  end

  # The prints the entry covers or affects.
  def prints
    ids = Array(field_changes["prints"]).map { |print| print["id"] }
    ids.empty? ? [] : PrintJob.where(id: ids).includes(:person, :print_part, :pickup_place).to_a
  end

  # Whoever has, or had, those prints.
  def print_people
    prints.map(&:person).uniq
  end
end
