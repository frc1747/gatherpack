# Actions on a whole request: writing it, sending it, and what the print
# team and followers do with it.
module PrintQueue
  module Actions
    module Requests
      # A new draft. attributes: PrintRequest::EDITABLE_FIELDS.
      def start_draft(by:, attributes: {})
        allow(access(by).may_ask?, "You can't ask for 3D prints.")

        print_request = PrintRequest.new(own_fields(attributes).merge(requested_by: by))
        check_new_date(print_request)
        print_request.save!
        print_request
      rescue ActiveRecord::RecordInvalid => e
        refuse(e.record.errors.full_messages.to_sentence)
      end

      # Changes the request's own fields.
      def edit(print_request, attributes, by:)
        change(print_request) do
          check_editable(print_request, by)
          print_request.assign_attributes(own_fields(attributes))
          check_new_date(print_request)
          changes = print_request.changes.transform_values { |pair| pair.map(&:as_json) }
          print_request.save!
          unless print_request.draft? || changes.empty?
            log(print_request, :edited, by: by, prints: held_prints(print_request), changes: changes)
          end
          print_request
        end
      end

      # Deletes a draft. Anything already sent is cancelled instead, so its
      # timeline stays. by: nil is the site clearing old drafts.
      def discard_draft(print_request, by:)
        change(print_request) do
          allow(by.nil? || access(by).requester?(print_request))
          refuse("Only a draft can be deleted. Cancel the request instead.") unless print_request.draft?

          print_request.destroy!
        end
      end

      def submit(print_request, by:)
        change(print_request) do
          allow(access(by).requester?(print_request))
          refuse("This request was already sent.") unless print_request.draft?

          check_ready_to_send(print_request, by)
          print_request.update!(status: :open, submitted_at: Time.current)
          log(print_request, :submitted, by: by, changes: { "status" => %w[draft open] })
          print_request
        end
      end

      # Sends a request back to the queue after changes were asked for. It
      # keeps its place (submitted_at).
      def resubmit(print_request, by:, comment: nil)
        change(print_request) do
          allow(access(by).requester?(print_request))
          refuse("Only a request that needs changes can be sent again.") unless print_request.changes_requested?

          check_ready_to_send(print_request, by)
          print_request.update!(status: :open)
          log(print_request, :submitted, by: by, changes: { "status" => %w[changes_requested open] }, comment: comment)
          finish_if_done(print_request, by: by)
          print_request
        end
      end

      # Sends a request back to its requester. Prints already taken carry on.
      def ask_for_changes(print_request, by:, comment:)
        change(print_request) do
          allow(access(by).prints? || access(by).manages?)
          refuse("Say what needs to change.") if comment.blank?
          refuse("This request isn't in the queue.") unless print_request.open?

          print_request.update!(status: :changes_requested)
          log(print_request, :changes_requested, by: by, changes: { "status" => %w[open changes_requested] }, comment: comment)
          print_request
        end
      end

      def decline(print_request, by:, comment: nil)
        change(print_request) do
          allow(access(by).manages?)
          refuse("This request can't be declined now.") unless print_request.open? || print_request.changes_requested?

          stop(print_request, :declined, by: by, comment: comment)
        end
      end

      # Open to the requester until everything is ready.
      def cancel(print_request, by:, comment: nil)
        change(print_request) do
          allow(access(by).requester?(print_request))
          refuse("Delete the draft instead.") if print_request.draft?
          refuse("This request is already over.") if print_request.finished?
          refuse("Everything is ready, so this can't be cancelled.") if print_request.everything_ready?

          stop(print_request, :cancelled, by: by, comment: comment)
        end
      end

      def comment(print_request, by:, comment:)
        change(print_request) do
          allow(access(by).sees?(print_request))
          refuse("Write a comment first.") if comment.blank?
          refuse("Comments can be added once the request is sent.") if print_request.draft?

          log(print_request, :commented, by: by, comment: comment)
        end
      end

      def follow(print_request, by:)
        change(print_request) do
          allow(access(by).sees?(print_request))
          refuse("This is your own request.") if access(by).requester?(print_request)
          next print_request if print_request.followed_by?(by)

          print_request.print_request_followers.create!(person: by)
          log(print_request, :followed, by: by)
          print_request
        end
      end

      def unfollow(print_request, by:)
        change(print_request) do
          follower = print_request.print_request_followers.find_by(person: by)
          next print_request if follower.nil?

          follower.destroy!
          print_request.print_request_followers.reset
          log(print_request, :unfollowed, by: by)
          print_request
        end
      end

      # Puts the request at the top of the queue, or back in its place.
      def set_do_first(print_request, by:, on: true)
        change(print_request) do
          allow(access(by).manages?)
          refuse("This request isn't in the queue.") if print_request.draft? || print_request.finished?

          set_flag(print_request, "do_first", on, :do_first, by: by)
        end
      end

      # Keeps the request's files when old ones are cleared.
      def keep_files(print_request, by:, on: true)
        change(print_request) do
          allow(access(by).requester?(print_request) || (access(by).manages? && !print_request.draft?))

          set_flag(print_request, "keep_files", on, :files_kept, by: by)
        end
      end

      # A new draft with the same parts and the current version of each
      # file, and with no due date or ASAP. A part whose file has been
      # cleared comes without one (PrintPart#design? is false).
      def duplicate(print_request, by:)
        allow(access(by).sees?(print_request))
        allow(access(by).may_ask?, "You can't ask for 3D prints.")

        PrintRequest.transaction(requires_new: true) do
          copy = PrintRequest.create!(requested_by: by, title: "#{print_request.display_title.first(190)} (copy)", purpose: print_request.purpose)
          print_request.print_parts.includes(print_files: { file_attachment: :blob }).each do |part|
            new_part = copy.print_parts.create!(part.slice(*PrintPart::EDITABLE_FIELDS).merge(position: part.position))
            [ part.current_file, *part.extra_files ].compact.select(&:stored?).each { |file| copy_file(file, new_part, by: by) }
          end
          copy
        end
      rescue ActiveRecord::RecordInvalid => e
        refuse(e.record.errors.full_messages.to_sentence)
      end

      private

      def check_editable(print_request, by)
        allow(access(by).requester?(print_request))
        refuse("This request can't be changed any more.") if print_request.finished?
      end

      # The request's own fields, with a blank ASAP read as off.
      def own_fields(attributes)
        fields = attributes.to_h.stringify_keys.slice(*PrintRequest::EDITABLE_FIELDS)
        fields["asap"] = on?(fields["asap"]) if fields.key?("asap")
        fields
      end

      # A date that's set or changed can't be past, and one that's been sent
      # can't be cleared. One left as it was may be either.
      def check_new_date(print_request)
        return unless print_request.needed_by_changed?

        check_date(print_request) unless print_request.draft? && print_request.needed_by.nil?
      end

      def check_date(print_request)
        refuse("Choose a due date.") if print_request.needed_by.nil?
        refuse("Choose today or later.") if print_request.needed_by < PrintQueue.today
      end

      def check_ready_to_send(print_request, by)
        refuse("Choose who prints first, on Setup.") if PrintQueue::Config.print_team.nil?
        allow(access(by).may_ask?, "You can't ask for 3D prints.")
        parts = print_request.print_parts.includes(:print_strength, :print_jobs, print_files: { file_attachment: :blob }).to_a
        refuse("Add at least one part.") if parts.empty?
        # A part already printed needs no file, which may have been cleared.
        without = parts.select { |part| part.still_to_print.positive? && !part.design? }
        refuse("Add a file or a link for #{without.map(&:name).to_sentence}.") if without.any?
        refuse("Say what it's for.") if print_request.purpose.blank?
        check_date(print_request)
      end

      # Ends a request early: prints not finished yet are given back, and
      # those already printed can still be handed over.
      def stop(print_request, status, by:, comment:)
        from = print_request.status
        stopped = print_request.print_jobs.where(status: %i[taken printing]).to_a
        stopped.each { |print| print.update!(status: :given_back, given_back_at: Time.current, planned_grams: nil) }
        print_request.update!(status: status, finished_at: Time.current)
        log(print_request, status, by: by, prints: stopped, changes: { "status" => [ from, status.to_s ] }, comment: comment)
        print_request
      end

      def set_flag(print_request, field, value, action, by:)
        value = on?(value)
        before = print_request[field]
        return print_request if before == value

        print_request.update!(field => value)
        log(print_request, action, by: by, changes: { field => [ before, value ] }) unless print_request.draft?
        print_request
      end

      def held_prints(print_request)
        print_request.print_jobs.in_hand.to_a
      end
    end
  end
end
