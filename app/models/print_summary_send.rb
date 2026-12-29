# The day the print queue's own summary email last went to a person (see
# PrintQueue::Reminders.digest), so it goes at most once a day.
class PrintSummarySend < ApplicationRecord
  belongs_to :person

  # Sends the summary (the block, which returns how many people it went to)
  # unless it already went to the person on this day. When nothing went, or
  # the block fails, the day is given back, so a later run can try again.
  # Returns the count.
  def self.once(person, on:)
    mark = create_or_find_by!(person_id: person.id) { |new_mark| new_mark.sent_on = on }
    previous = mark.previously_new_record? ? nil : mark.sent_on
    return 0 if previous && where(id: mark.id).where.not(sent_on: on).update_all(sent_on: on, updated_at: Time.current).zero?

    told = 0
    begin
      told = yield.to_i
    ensure
      release(mark, previous) if told.zero?
    end
    told
  end

  def self.release(mark, previous)
    previous ? where(id: mark.id).update_all(sent_on: previous) : where(id: mark.id).delete_all
  end
  private_class_method :release
end
