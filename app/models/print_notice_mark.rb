# One once-only reminder sent about a request, or about one print of it.
class PrintNoticeMark < ApplicationRecord
  belongs_to :print_request
  belongs_to :print_job, optional: true

  # Sends the reminder (the block, which returns how many people it went to)
  # unless it already went out for this occasion (detail). When no one was
  # told, or the block fails, the claim is given back, so a later run can
  # try again. Returns the count.
  def self.once(print_request, kind, detail, print: nil)
    key = { print_request_id: print_request.id, print_job_id: print&.id, kind: kind.to_s }
    previous = claim(key, detail.to_s)
    return 0 if previous.nil?

    told = 0
    begin
      told = yield.to_i
    ensure
      release(key, previous) if told.zero?
    end
    told
  end

  # What the mark held before this claim ({} for a new one), or nil when the
  # occasion was already claimed (also when two jobs race for it).
  def self.claim(key, detail)
    mark = create_or_find_by!(key) do |new_mark|
      new_mark.detail = detail
      new_mark.sent_at = Time.current
    end
    return {} if mark.previously_new_record?

    before = mark.slice(:detail, :sent_at)
    where(id: mark.id).where.not(detail: detail).update_all(detail: detail, sent_at: Time.current, updated_at: Time.current) == 1 ? before : nil
  end

  def self.release(key, previous)
    mark = find_by(key)
    previous.empty? ? mark&.destroy : mark&.update_columns(previous)
  end
  private_class_method :claim, :release
end
