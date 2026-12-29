# Daily: the once-only reminders for requests needed soon, prints past their
# date and prints nobody has picked up.
class PrintQueue::ReminderJob < ApplicationJob
  queue_as :default

  def perform
    PrintQueue::Reminders.needed_soon
    PrintQueue::Reminders.overdue
    PrintQueue::Reminders.overdue_managers
    PrintQueue::Reminders.not_picked_up
  end
end
