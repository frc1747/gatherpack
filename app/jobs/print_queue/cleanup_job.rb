# Nightly: counts prints left at a pickup place for 14 days as collected,
# deletes the files of requests finished long ago, and deletes drafts
# nobody has touched for 30 days.
class PrintQueue::CleanupJob < ApplicationJob
  queue_as :default

  def perform
    PrintQueue::Reminders.collect_old
    PrintQueue::Reminders.clear_files
    PrintQueue::Reminders.discard_drafts
  end
end
