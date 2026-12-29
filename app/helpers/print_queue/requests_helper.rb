# The request form's choices, and the words on a 3D print request's page.
module PrintQueue
  module RequestsHelper
    TIMELINE_WORDS = {
      "submitted" => "Sent", "edited" => "Changed", "file_added" => "Added a file", "file_replaced" => "Added a new version",
      "file_removed" => "Removed a file", "taken" => "Took it to print", "started" => "Started printing", "printed" => "Printed",
      "dropped_off" => "Dropped off", "handed_over" => "Handed over", "given_back" => "Put back in the queue",
      "expected_changed" => "Changed when it will be ready", "collected" => "Got it", "problem" => "Reported a problem",
      "changes_requested" => "Asked for changes", "declined" => "Declined", "cancelled" => "Cancelled", "commented" => "Commented",
      "do_first" => "Marked Do first", "files_kept" => "Chose to keep the files", "done" => "Done"
    }.freeze
    # Following shows in its own line, not the timeline.
    TIMELINE_HIDDEN = %w[followed unfollowed].freeze

    FIELD_WORDS = {
      "title" => "Request name", "purpose" => "What it's for", "needed_by" => "Needed by", "name" => "Name", "quantity" => "How many",
      "url" => "Link", "print_material" => "Material", "print_color" => "Color", "print_strength" => "How strong", "units" => "File units",
      "orientation" => "Which way up", "supports" => "Supports", "layer_height" => "Layer height", "walls" => "Walls",
      "infill_percent" => "Infill", "must_fit" => "Must fit exactly", "finishing" => "Finishing", "note" => "Note",
      "added" => "Added", "removed" => "Removed", "filename" => "File", "expected_on" => "Expected", "place" => "Where"
    }.freeze

    # -- The form --------------------------------------------------------------

    # A managed list's rows to pick from, with the one already picked even
    # when it has been retired since.
    def print_request_list_options(model, current_id)
      @print_list_rows ||= {}
      rows = (@print_list_rows[model] ||= model.ordered.to_a)
      rows.select { |row| row.active? || row.id == current_id }.map do |row|
        # "Strong: takes load or hits"
        description = row.try(:description).to_s.sub(/\A[[:upper:]](?=[[:lower:]])/, &:downcase)
        [ [ row.name, description.presence ].compact.join(": "), row.id ]
      end
    end

    # Remove works at once, on a sent request too, so it asks first.
    def print_request_remove_part_question(part)
      "Remove #{part.name_was}#{" and its files" if part.print_files.any?}? This happens right away and can't be undone."
    end

    def print_request_remove_file_question(file)
      "Remove #{file.filename} from #{file.print_part.name_was}? This happens right away and can't be undone."
    end

    # The needed-by quick picks, each { label:, value:, checked: }. "pick"
    # shows the date box and "" is No rush.
    def print_request_needed_by_picks(needed_by, person)
      today = Date.current
      picks = [ { label: "ASAP", value: today.iso8601 }, { label: "This week", value: today.end_of_week.iso8601 } ]
      event = Event.where(team_id: person.all_team_ids, start_time: Time.current..).order(:start_time).first
      if event
        before = [ event.start_time.to_date - 1, today ].max
        picks << { label: "Before #{event.name.presence || "the next event"}", value: before.iso8601 }
      end
      picks.push({ label: "Pick a date", value: "pick" }, { label: "No rush", value: "" })
      checked = needed_by ? picks.find { |pick| pick[:value] == needed_by.iso8601 } || picks[-2] : picks[-1]
      checked[:checked] = true
      picks
    end

    # -- The list --------------------------------------------------------------

    # A heading that sorts every page of the list. Its name is marked, so
    # Columns doesn't take the sort arrow for a part of it.
    def print_request_sort_link(search, attribute, label)
      sort_link(search, attribute) { tag.span(label, data: { column_chooser_label: true }) }
    end

    # -- The request page ------------------------------------------------------

    # "#142 · Requester Example · Needed by December 30, 2026"
    def print_request_summary(print_request)
      parts = [ print_request.number_text, print_request.requested_by.identifier_name ]
      parts << "Needed by #{l print_request.needed_by, format: :long}" if print_request.needed_by
      parts << "Do first" if print_request.do_first? && !print_request.finished?
      parts.join(" · ")
    end

    # The state, then who has it and when it's expected, and where to pick
    # up what's ready.
    def print_request_state_text(print_request)
      prints = print_request.print_parts.flat_map(&:live_prints)
      places = prints.select(&:ready?).filter_map { |print| print.pickup_place&.name }.uniq
      people = prints.select(&:in_hand?).group_by(&:person).map do |person, own|
        date = own.filter_map(&:expected_on).max
        [ "#{person.identifier_name} has #{own.sum(&:quantity)}", ("expected #{l date, format: :short}" if date) ].compact.join(", ")
      end
      [ print_request.state_words, places.to_sentence.presence, *people ].compact.join(" · ")
    end

    # "1 to print · 2 being printed · 1 ready to pick up"
    def print_request_part_progress(part)
      request = part.print_request
      return if request.draft?

      counts = part.live_prints.group_by(&:status).transform_values { |prints| prints.sum(&:quantity) }
      left = part.still_to_print
      words = []
      words << (part.waiting_for_file? ? "#{left} waiting for a new file" : "#{left} to print") if left.positive? && !request.finished?
      { "taken" => "taken", "printing" => "being printed", "printed" => "printed", "ready" => "ready to pick up",
        "collected" => "picked up" }.each { |status, text| words << "#{counts[status]} #{text}" if counts[status] }
      words.join(" · ")
    end

    # Material, color and strength, always; the numbers behind the strength
    # only for the people printing.
    def print_request_part_choices(part)
      strength = part.print_strength&.name || "not sure"
      if PrintQueue::Access.for(current_user.person).then { |access| access.prints? || access.manages? }
        numbers = print_request_part_numbers(part.settings)
        strength += " (#{numbers})" if numbers.present?
      end
      [ "Material: #{part.print_material&.name || "not sure"}", "Color: #{part.print_color&.name || "any"}", "How strong: #{strength}" ].join(" · ")
    end

    # What was filled in under More details, as [label, text] pairs.
    def print_request_part_details(part)
      {
        "File units" => PrintPart::UNITS[part.units], "Which way up" => part.orientation, "Supports" => PrintPart::SUPPORTS[part.supports],
        "Asked for" => print_request_part_numbers(part.slice(:layer_height, :walls, :infill_percent).symbolize_keys).presence,
        "Must fit exactly" => part.must_fit, "Finishing" => part.finishing, "Note" => part.note
      }.compact_blank.to_a
    end

    # "Some are already printed from version 1. Print those again?", or nil
    # when none are.
    def print_request_reprint_question(part)
      made = part.print_jobs.select { |print| print.printing? || print.printed? || print.ready? || print.collected? }
      return if made.empty?

      versions = made.filter_map { |print| print.print_file&.version }.uniq.sort
      from = versions.any? ? " from #{"version".pluralize(versions.size)} #{versions.to_sentence}" : ""
      "Some are already printed#{from}. Print those again?"
    end

    # The prints this viewer can say something is wrong with.
    def print_request_problem_prints(part)
      part.print_jobs.select { |print| policy(print).problem? }
    end

    # The action row: the viewer's job, then the rest in More.
    def print_request_actions(print_request)
      request_policy = policy(print_request)
      person = current_user.person
      following = print_request.followed_by?(person)
      sent_back = print_request.changes_requested? && request_policy.resubmit?

      [
        *print_request_jobs(print_request),
        screen_action("Edit", edit_print_queue_request_path(print_request), style: :warning, more: !sent_back,
          visible: request_policy.update? && !print_request.draft?),
        screen_action("Download all", download_all_print_queue_request_path(print_request), more: true, data: { turbo: false },
          visible: request_policy.download_all? && print_request.print_parts.any? { |part| part.print_files.any?(&:stored?) }),
        screen_action("Duplicate", duplicate_print_queue_request_path(print_request), method: :post, more: true,
          visible: request_policy.duplicate? && !print_request.draft?),
        screen_action(following ? "Stop following" : "Follow", follow_print_queue_request_path(print_request),
          method: following ? :delete : :post, more: true, visible: request_policy.follow?),
        screen_action(print_request.do_first? ? "Stop doing first" : "Do first",
          do_first_print_queue_request_path(print_request, on: print_request.do_first? ? "0" : "1"),
          method: :post, more: true, visible: request_policy.do_first?),
        screen_action(print_request.keep_files? ? "Stop keeping these files" : "Keep these files",
          keep_files_print_queue_request_path(print_request, on: print_request.keep_files? ? "0" : "1"),
          method: :post, more: true, visible: request_policy.keep_files? && !print_request.draft?),
        screen_action("Ask for changes", print_queue_request_path(print_request, step: "ask_for_changes"), more: true,
          visible: request_policy.ask_for_changes?),
        screen_action("Decline", print_queue_request_path(print_request, step: "decline"), destructive: true, more: true,
          visible: request_policy.decline?),
        screen_action("Delete draft", print_queue_request_path(print_request), method: :delete, destructive: true,
          confirm: "Delete this draft and its files?", visible: request_policy.destroy?),
        screen_action("Cancel request", cancel_print_queue_request_path(print_request), method: :post, destructive: true,
          confirm: "Cancel this request? Anyone printing it is told to stop.", visible: request_policy.cancel?)
      ]
    end

    # -- The timeline ----------------------------------------------------------

    def print_request_timeline_events(print_request)
      print_request.events.includes(:actor, :print_part).reject { |event| event.action.in?(TIMELINE_HIDDEN) }
    end

    def print_request_timeline_action(event)
      changes = event.field_changes
      case event.action
      when "submitted" then changes.dig("status", 0) == "changes_requested" ? "Sent again" : "Sent"
      when "file_replaced" then "Added version #{Array(changes["version"]).last}"
      when "do_first" then Array(changes["do_first"]).last ? "Marked Do first" : "Took off Do first"
      when "files_kept" then Array(changes["keep_files"]).last ? "Chose to keep the files" : "Stopped keeping the files"
      when "collected" then event.actor ? "Got it" : "Counted as picked up"
      else TIMELINE_WORDS.fetch(event.action, event.action.humanize)
      end
    end

    # What the entry is about: the prints it moved, or the part it changed.
    # Prints a change only affects aren't listed, and a change to the whole
    # request names no part, though it records one when it affects one print.
    def print_request_timeline_subject(event)
      return if event.action.in?(%w[cancelled declined])
      return if event.action == "edited" && event.field_changes.keys.intersect?(PrintRequest::EDITABLE_FIELDS)

      prints = Array(event.field_changes["prints"])
      if prints.any? && !event.action.in?(%w[edited file_added file_replaced file_removed])
        prints.map { |print| "#{print["quantity"]} × #{print["part"]}" }.to_sentence
      else
        event.print_part&.name
      end
    end

    # The rest of what changed, a line each. Filament is for the filament
    # report, not the timeline.
    def print_request_timeline_changes(event)
      changes = event.field_changes.except("prints", "status", "version", "do_first", "keep_files", "grams", "filament_owner")
      good, of, rest, fix, reprint = changes.values_at("good", "of", "rest", "fix", "reprint")
      lines = []
      lines << "#{good} of #{of} came out. #{rest == "queue" ? "The rest went back in the queue." : "The rest will be printed again."}" if of && good != of
      lines << (fix == "design" ? "The design will be fixed" : "To be printed again") if fix
      lines << "Those already printed will be printed again" if reprint
      lines + changes.except("good", "of", "rest", "fix", "reprint").map do |field, value|
        label = FIELD_WORDS.fetch(field, field.humanize)
        next "#{label}: #{value}" unless value.is_a?(Array)

        before, after = value.map { |one| print_request_timeline_value(field, one) }
        before ? "#{label}: #{before} → #{after || "none"}" : "#{label}: #{after}"
      end
    end

    private

    # The one thing the requester is here to do: finish a draft, send one
    # again or say they got it. The print team's Take is on the page itself.
    def print_request_jobs(print_request)
      request_policy = policy(print_request)
      ready = print_request.print_parts.flat_map(&:print_jobs).select { |print| print.ready? && policy(print).collect? }
      [
        screen_action("Finish request", edit_print_queue_request_path(print_request), style: :primary,
          visible: request_policy.update? && print_request.draft?),
        screen_action("Send again", resubmit_print_queue_request_path(print_request), method: :post, style: :primary,
          visible: request_policy.resubmit?),
        screen_action("Got it", collect_print_queue_prints_path(ids: ready.map(&:id)), method: :post, style: :primary, visible: ready.any?)
      ]
    end

    def print_request_part_numbers(settings)
      height, walls, infill = settings.values_at(:layer_height, :walls, :infill_percent)
      [ ("#{number_with_precision(height, strip_insignificant_zeros: true)} mm layers" if height), (pluralize(walls, "wall") if walls),
        ("#{infill}% infill" if infill) ].compact.join(", ")
    end

    def print_request_timeline_value(field, value)
      return if value.blank?

      case field
      when "needed_by", "expected_on" then l(Date.parse(value.to_s), format: :long)
      when "units" then PrintPart::UNITS.fetch(value, value)
      when "supports" then PrintPart::SUPPORTS.fetch(value, value)
      when "infill_percent" then "#{value}%"
      when "layer_height" then "#{number_with_precision(value, strip_insignificant_zeros: true)} mm"
      else value.to_s
      end
    end
  end
end
