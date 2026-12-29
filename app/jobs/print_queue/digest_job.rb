# Daily: the print queue's own summary email (PrintQueue::Reminders.digest),
# for the people whose choice is a summary while Summaries doesn't send it.
class PrintQueue::DigestJob < ApplicationJob
  queue_as :default

  def perform
    PrintQueue::Reminders.digest
  end
end
