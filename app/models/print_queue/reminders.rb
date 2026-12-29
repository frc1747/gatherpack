# The things the print queue does on a schedule, each called by a job in
# app/jobs/print_queue/. Every one does nothing while the feature is turned
# off, and returns how many it dealt with. The reminders go out once, and
# again only when the date they're about changes: PrintNoticeMark remembers
# them. One that fails is reported and doesn't stop the rest.
module PrintQueue
  module Reminders
    NEEDED_SOON_DAYS = 3
    OVERDUE_DAYS = 1
    OVERDUE_MANAGERS_DAYS = 4
    NOT_PICKED_UP_DAYS = 5
    COLLECT_AFTER_DAYS = 14
    DRAFT_DAYS = 30

    module_function

    # Whether a needed-by date is within 3 days, or already past.
    def soon?(date, today: PrintQueue.today)
      date.present? && date <= today + NEEDED_SOON_DAYS
    end

    # The print queue's own daily summary for each person whose choice is a
    # summary, while Summaries isn't there to send it. Without Summaries
    # there's no Weekly Infodump to carry it, so a weekly choice gets it
    # daily too. It goes to each person once a day however often it runs
    # (PrintSummarySend).
    def digest(now: Time.current)
      return 0 unless PrintQueue.enabled?
      return 0 if defined?(GatherPack::Digests) && GatherPack::Digests.handles?(PrintQueue::Config::DIGEST_KEY)

      since = now - 1.day
      digest_candidates(since).count do |person|
        next false unless %i[daily weekly].include?(PrintQueue::Config.delivery_for(person))

        guarded("digest") do
          PrintSummarySend.once(person, on: PrintQueue.local(now).to_date) { PrintNotices.new.digest(person, PrintQueue::Digest.new(person, since: since)) }
        end.positive?
      end
    end

    # Needed within 3 days and not fully taken: the print team. One whose
    # date has already passed is included if it never had this reminder (it
    # may have been sent, or changed, on the day it was needed).
    def needed_soon(today: PrintQueue.today)
      return 0 unless PrintQueue.enabled?

      soon = PrintRequest.to_take.where(needed_by: ..(today + NEEDED_SOON_DAYS))
      reminded = PrintNoticeMark.where(kind: "needed_soon").select(:print_request_id)
      soon = soon.where(needed_by: today..).or(soon.where.not(id: reminded))
      soon.includes(print_parts: :print_jobs).to_a.count do |print_request|
        guarded("needed_soon") do
          PrintNoticeMark.once(print_request, "needed_soon", print_request.needed_by.iso8601) { PrintNotices.new.needed_soon(print_request) }
        end.positive?
      end
    end

    # A day past the date its taker gave: that person, in one email.
    def overdue(today: PrintQueue.today)
      return 0 unless PrintQueue.enabled?

      late_prints(today - OVERDUE_DAYS).group_by(&:person).count do |person, prints|
        guarded("overdue") do
          once_together(prints, "overdue", ->(print) { print.expected_on.iso8601 }) { |fresh| PrintNotices.new.overdue(person, fresh) }
        end.positive?
      end
    end

    # 4 days past it: the print team's managers, in one email.
    def overdue_managers(today: PrintQueue.today)
      return 0 unless PrintQueue.enabled?

      guarded("overdue_managers") do
        once_together(late_prints(today - OVERDUE_MANAGERS_DAYS), "overdue_managers", ->(print) { print.expected_on.iso8601 }) do |fresh|
          PrintNotices.new.overdue_managers(fresh)
        end
      end
    end

    # Ready for 5 days and not picked up: the requester and followers, one
    # email per request.
    def not_picked_up(now: Time.current)
      return 0 unless PrintQueue.enabled?

      ready_since(PrintQueue.local(now) - NOT_PICKED_UP_DAYS.days).count do |print_request, prints|
        guarded("not_picked_up") do
          once_together(prints, "not_picked_up", ->(print) { print.ready_at.to_i.to_s }) { |fresh| PrintNotices.new.not_picked_up(print_request, fresh) }
        end.positive?
      end
    end

    # Prints ready for 14 days count as collected, so requests don't stay
    # open forever.
    def collect_old(now: Time.current)
      return 0 unless PrintQueue.enabled?

      ready_since(PrintQueue.local(now) - COLLECT_AFTER_DAYS.days).count do |_, prints|
        guarded("collect_old") do
          PrintQueue::Actions.collect(prints, by: nil).size
        rescue PrintQueue::Refused
          0 # picked up in the meantime
        end.positive?
      end
    end

    # Deletes the files of requests finished longer ago than the setting.
    # The request, its timeline and its file names stay.
    def clear_files(now: Time.current)
      return 0 unless PrintQueue.enabled?

      months = PrintQueue::Config.keep_files_months
      return 0 if months.nil?

      cutoff = PrintQueue.local(now) - months.months
      clearable(cutoff).to_a.count { |print_request| guarded("clear_files") { clear(print_request, cutoff) ? 1 : 0 }.positive? }
    end

    # Deletes drafts nobody has touched for 30 days, files included.
    def discard_drafts(now: Time.current)
      return 0 unless PrintQueue.enabled?

      cutoff = PrintQueue.local(now) - DRAFT_DAYS.days
      PrintRequest.draft.where(updated_at: ...cutoff).to_a.count do |print_request|
        guarded("discard_drafts") do
          print_request.with_lock do
            next 0 unless print_request.draft? && untouched?(print_request, cutoff)

            PrintQueue::Actions.discard_draft(print_request, by: nil)
            1
          end
        end.positive?
      end
    end

    # Everyone who could have something in a digest: the print team, and
    # the people on requests with news since then.
    def digest_candidates(since)
      ids = PrintRequestEvent.where(action: PrintQueue::Digest::ACTIONS, created_at: since..).select(:print_request_id)
      people = Person.where(id: PrintRequest.where(id: ids).select(:requested_by_id))
        .or(Person.where(id: PrintRequestFollower.where(print_request_id: ids).select(:person_id)))
        .or(Person.where(id: PrintJob.in_hand.where(print_part_id: PrintPart.where(print_request_id: ids).select(:id)).select(:person_id)))
        .includes(:user).to_a
      (PrintQueue::Recipients.print_team + people).uniq.select { |person| person.user&.email.present? }
    end

    # Nobody is waiting for a print of a request that's over.
    def late_prints(latest)
      parts = PrintPart.where(print_request_id: PrintRequest.unfinished.select(:id))
      PrintJob.in_hand.where(expected_on: ..latest, print_part_id: parts.select(:id)).includes(person: :user, print_part: :print_request).order(:expected_on, :id).to_a
    end

    # { request => its prints that have been ready since before then }
    def ready_since(time)
      PrintJob.ready.where(ready_at: ..time).includes(:pickup_place, print_part: :print_request).order(:ready_at, :id)
        .group_by { |print| print.print_part.print_request }
    end

    # Marks each print's reminder as sent and yields, once, those that
    # hadn't been. The marks are given back when nobody was told, as in
    # PrintNoticeMark.once.
    def once_together(prints, kind, detail, fresh = [], &tell)
      print, *rest = prints
      return fresh.any? ? tell.call(fresh) : 0 if print.nil?

      claimed = false
      told = PrintNoticeMark.once(print.print_part.print_request, kind, detail.call(print), print: print) do
        claimed = true
        once_together(rest, kind, detail, fresh + [ print ], &tell)
      end
      claimed ? told : once_together(rest, kind, detail, fresh, &tell)
    end

    def clearable(cutoff)
      PrintRequest.where(status: PrintRequest::FINISHED_STATUSES, keep_files: false, files_cleared_at: nil, finished_at: ...cutoff)
    end

    # Checks again under the request's lock, as it may have been reopened or
    # kept since. The stored files go once that's committed: Active Storage
    # leaves one that a duplicated request still uses.
    def clear(print_request, cutoff)
      blobs = print_request.with_lock do
        next unless clearable(cutoff).exists?(id: print_request.id)

        files = PrintFile.where(print_part_id: print_request.print_parts.select(:id)).includes(file_attachment: :blob)
        attachments = files.filter_map(&:file_attachment)
        stored = attachments.map(&:blob)
        attachments.each(&:delete)
        print_request.update!(files_cleared_at: Time.current)
        stored
      end
      blobs&.each(&:purge_later)
    end

    # A draft's parts and files are saved without touching it.
    def untouched?(print_request, cutoff)
      parts = PrintPart.where(print_request_id: print_request.id)
      print_request.updated_at < cutoff && parts.where(updated_at: cutoff..).none? &&
        PrintFile.where(print_part_id: parts.select(:id), updated_at: cutoff..).none?
    end

    # The block's count, or 0 when it fails, which is reported.
    def guarded(task, &block)
      Rails.error.handle(context: { print_queue: task }, fallback: -> { 0 }, &block)
    end
    private_class_method :digest_candidates, :late_prints, :ready_since, :once_together, :clearable, :clear, :untouched?, :guarded
  end
end
