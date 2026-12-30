# Actions on prints: taking parts, printing them, handing them over, and
# what happens when one goes wrong. Each step is by the person who has the
# print; managers can also drop one off, or put one back in the queue.
module PrintQueue
  module Actions
    module Prints
      HELD_BY_ANOTHER = "Someone else has this print.".freeze
      private_constant :HELD_BY_ANOTHER

      # Takes parts to print: one print for each. parts: { part id (or neat
      # id) => how many }, or nil for everything still to print. Returns the
      # prints.
      def take(print_request, by:, expected_on:, parts: nil, printer: nil)
        change(print_request) do
          allow(access(by).prints?, "Only the print team can take 3D prints.")
          refuse("This request isn't in the queue any more.") unless print_request.open?
          date = date_from(expected_on)
          check_printer(printer, by)

          available = print_request.print_parts.includes(:print_jobs).to_a
          wanted = parts.nil? ? available.to_h { |part| [ part, part.to_take ] } : wanted_parts(available, parts)
          wanted = wanted.select { |_, quantity| quantity.positive? }
          if wanted.empty?
            refuse(parts.nil? || available.sum(&:to_take).zero? ? nothing_to_take(available) : "Choose how many to take.")
          end

          prints = wanted.map do |part, quantity|
            part.print_jobs.create!(person: by, quantity: quantity, expected_on: date, printer: printer, taken_at: Time.current)
          end
          log(print_request, :taken, by: by, prints: prints, changes: { "expected_on" => [ nil, date.iso8601 ] })
          prints
        end
      end

      # Records the version it's being printed from and what it's printed
      # with. material: and color: a row of their list, or its id; blank is
      # as the request asks. grams: what the slicer says it will use.
      def start(print, by:, material: nil, color: nil, grams: nil, filament_owner: nil)
        change_print(print) do |print_request|
          allow_holder(print, by)
          refuse("This print was already started.") unless print.taken?

          load_filament(print, material, color, filament_owner)
          print.planned_grams = grams_from(grams)
          print.update!(status: :printing, started_at: Time.current, print_file: print.print_part.current_file)
          log(print_request, :started, by: by, prints: print,
            changes: { **filament_changes(print), "grams" => print.planned_grams&.to_f, "filament_owner" => print.filament_owner }.compact)
          print
        end
      end

      # good: how many came out (all of them when nil). When fewer did, rest:
      # says what happens to the others: :again keeps them with this person
      # as a print of their own, :queue puts them back. Returns the print,
      # which stands for the good ones; with none good it's either taken
      # again or given back. grams: what it really used: as planned at Start
      # when it isn't given, and not weighed when it's blank. material:,
      # color: and filament_owner: as #start, and only for one that was never
      # started: any other said them there.
      def printed(print, by:, good: nil, rest: nil, grams: :planned, material: nil, color: nil, filament_owner: nil)
        change_print(print) do |print_request|
          allow_holder(print, by)
          refuse("This print isn't being printed.") unless print.taken? || print.printing?
          total = print.quantity
          good = good.blank? ? total : whole_number(good, "Say how many came out.")
          refuse("Choose a number from 0 to #{total}.") unless good.between?(0, total)
          rest = rest.to_s.presence&.to_sym
          refuse("Say what happens to the rest.") if good < total && !rest.in?(%i[again queue])

          never_started = print.taken?
          load_filament(print, material, color, filament_owner) if never_started
          used = weigh(print, grams)
          # This attempt's own filament, for PrintQueue::FilamentReport.
          filament = { **filament_changes(print), "grams" => used, "filament_owner" => print.filament_owner }.compact
          filament.delete("printed_in") unless never_started
          print.print_file ||= print.print_part.current_file
          if good.zero?
            nothing_came_out(print, rest)
          else
            print_again(print, total - good) if good < total && rest == :again
            print.update!(status: :printed, quantity: good, printed_at: Time.current)
          end
          changes = { "good" => good, "of" => total }
          changes["rest"] = rest.to_s if good < total
          changes.merge!(filament)
          log(print_request, :printed, by: by, prints: print, changes: changes)
          print
        end
      end

      # Leaves finished prints at a pickup place. A place marked handed_over
      # means they went straight to whoever asked, so they're collected. By
      # whoever has them, or a manager who has the parts in hand.
      def drop_off(prints, by:, place:)
        refuse("Say where you left it.") unless place.is_a?(PrintPickupPlace)

        now = Time.current
        change_prints(prints) do |print_request, own|
          own.each do |print|
            allow(access(by).holds?(print) || access(by).manages?, HELD_BY_ANOTHER)
            refuse("#{print.identifier_name} isn't printed yet.") if print.taken? || print.printing?
            refuse("#{print.identifier_name} was already dropped off.") unless print.printed?

            step = place.handed_over? ? { status: :collected, collected_at: now } : { status: :ready, ready_at: now }
            print.update!(pickup_place: place, **step)
          end
          log(print_request, place.handed_over? ? :handed_over : :dropped_off, by: by, prints: own, changes: { "place" => place.name })
          finish_if_done(print_request, by: by)
        end
      end

      # Puts a print that isn't finished back in the queue, or several at
      # once: by whoever has it, a manager, or the site (by: nil) when they
      # leave the print team. A manager can also put back a printed one that
      # never turned up. The site takes back only prints not started yet,
      # and passes over any started since the caller looked. Returns what it
      # was given.
      def give_back(prints, by:, comment: nil)
        change_prints(prints) do |print_request, own|
          own = own.select(&:taken?) if by.nil?
          refuse("Only a print that isn't finished can go back in the queue.") if own.empty?
          own.each do |print|
            allow(by.nil? || access(by).holds?(print) || access(by).manages?)
            missing = print.printed? && access(by).manages?
            refuse("Only a print that isn't finished can go back in the queue.") unless print.taken? || print.printing? || missing

            print.update!(status: :given_back, given_back_at: Time.current, planned_grams: nil)
          end
          log(print_request, :given_back, by: by, prints: own, comment: comment)
        end
        prints
      end

      def change_expected(print, by:, on:)
        change_print(print) do |print_request|
          allow_holder(print, by)
          refuse("This print was already handed over.") unless print.in_hand?
          date = date_from(on)
          before = print.expected_on
          next print if before == date

          print.update!(expected_on: date)
          log(print_request, :expected_changed, by: by, prints: print, changes: { "expected_on" => [ before&.iso8601, date.iso8601 ] })
          print
        end
      end

      # "Got it", by the requester or a follower, or by the site (by: nil)
      # when prints have been ready for a long time.
      def collect(prints, by:)
        change_prints(prints) do |print_request, own|
          allow(by.nil? || access(by).receives?(print_request))
          own.each do |print|
            refuse("#{print.identifier_name} isn't waiting to be picked up.") unless print.ready?

            print.update!(status: :collected, collected_at: Time.current)
          end
          log(print_request, :collected, by: by, prints: own)
          finish_if_done(print_request, by: by)
        end
      end

      # Something wrong with a print that's ready or collected. fix: :again
      # puts that many back in the queue; :design does too, but holds the
      # part until a new version of its file is added. Reopens a request
      # that was done. Returns the rejected print.
      def problem(print, by:, comment:, quantity: nil, fix: :again)
        change_print(print) do |print_request|
          allow(access(by).receives?(print_request))
          refuse("This request is over, so it can't be printed again.") if print_request.declined? || print_request.cancelled?
          refuse("Report a problem once the print is ready.") unless print.ready? || print.collected?
          refuse("Say what's wrong.") if comment.blank?
          fix = fix.to_s.to_sym
          refuse("Choose what happens next.") unless fix.in?(%i[again design])
          count = quantity.blank? ? print.quantity : whole_number(quantity, "Say how many have the problem.")
          refuse("Choose a number from 1 to #{print.quantity}.") unless count.between?(1, print.quantity)

          rejected = count < print.quantity ? split(print, count) : print
          rejected.update!(status: :rejected, rejected_at: Time.current, note: comment.to_s.strip)
          part = print.print_part
          # With its file cleared there's nothing to print again from.
          part.update!(waiting_for_file: true) if fix == :design || !part.design?
          changes = { "fix" => fix.to_s }
          if print_request.done?
            print_request.update!(status: :open, finished_at: nil, files_cleared_at: nil)
            changes["status"] = %w[done open]
          end
          log(print_request, :problem, by: by, prints: rejected, changes: changes, comment: comment)
          rejected
        end
      end

      private

      def allow_holder(print, by)
        allow(access(by).holds?(print), HELD_BY_ANOTHER)
      end

      def date_from(value)
        value = PrintQueue.local(value) if value.acts_like?(:time)
        date = value.respond_to?(:to_date) && !value.is_a?(String) ? value.to_date : Date.iso8601(value.to_s.strip)
        refuse("Choose today or a later day.") if date < PrintQueue.today
        refuse("Choose a day within the next year.") if date > PrintQueue.today + 1.year
        date
      rescue ArgumentError # Date::Error, or text too long to be a date
        refuse("Say when it will be ready.")
      end

      def check_printer(printer, by)
        return if printer.nil? || printer.usable_by?(by)

        refuse("#{printer.name} isn't taking prints now.") if printer.active? && printer.group_owned?
        refuse("Choose one of your own printers, or one of the group's.")
      end

      def wanted_parts(available, parts)
        parts.to_h.to_h do |key, count|
          part = available.find { |candidate| candidate.id == key.to_s || candidate.to_param == key.to_s } || refuse(GONE)
          count = count.blank? ? 0 : whole_number(count, "Choose how many to take.")
          refuse("Choose how many to take.") if count.negative?
          refuse(being_fixed([ part ])) if count.positive? && part.waiting_for_file?
          refuse(just_taken(available)) if count > part.to_take

          [ part, count ]
        end
      end

      def being_fixed(parts)
        "The design of #{parts.map(&:name).to_sentence} is being fixed."
      end

      def nothing_to_take(available)
        held = available.select { |part| part.waiting_for_file? && part.still_to_print.positive? }
        held.any? ? being_fixed(held) : just_taken(available)
      end

      def just_taken(available)
        left = available.select { |part| part.to_take.positive? }.map { |part| "#{part.to_take} × #{part.name}" }
        "Someone just took this. #{left.any? ? "Still to print: #{left.to_sentence}." : "Nothing is left to take."}"
      end

      # What's left blank isn't said.
      def load_filament(print, material, color, filament_owner)
        part = print.print_part
        print.print_material = material.presence && from_list(PrintMaterial, material, part.print_material_id)
        print.print_color = color.presence && from_list(PrintColor, color, part.print_color_id)
        print.filament_owner = filament_owner.presence&.to_s
      end

      # A retired row only when it's the one asked for.
      def from_list(list, row, asked_id)
        row = list.find_by(id: row) unless row.is_a?(list)
        return row if row && (row.active? || row.id == asked_id)

        refuse("Choose a #{list == PrintColor ? "color" : "filament"} from the list.")
      end

      # What was said, by name for the timeline and by id for
      # PrintQueue::FilamentReport. printed_in: only when it isn't what was
      # asked for; "not sure" and "any" ask for nothing.
      def filament_changes(print)
        part = print.print_part
        chosen = [ [ print.print_material, part.print_material ], [ print.print_color, part.print_color ] ]
        other = chosen.any? { |used, asked| used && asked && used != asked }
        { "material_id" => print.print_material_id, "material" => print.print_material&.name, "color" => print.print_color&.name,
          "printed_in" => ([ print.material_used, print.color_used ].compact.map(&:name) if other) }.compact
      end

      # Grams add up when some of it had to be printed again. Returns what
      # was used this time, or nil when it wasn't weighed.
      def weigh(print, grams)
        used = grams == :planned ? print.planned_grams&.to_f : grams_from(grams)
        return if used.nil?

        print.grams = print.grams.to_f + used
        used
      end

      def grams_from(value)
        return if value.blank?

        grams = Float(value.to_s.strip, exception: false)
        refuse("Grams must be a number, zero or more.") if grams.nil? || !grams.finite? || grams.negative?
        grams.round(1)
      end

      # What it's printed with is asked again at the next Start.
      def nothing_came_out(print, rest)
        print.planned_grams = nil
        if rest == :again
          print.update!(status: :taken, started_at: nil, print_file: nil, print_material: nil, print_color: nil, filament_owner: nil)
        else
          print.update!(status: :given_back, given_back_at: Time.current)
        end
      end

      def print_again(print, quantity)
        print.print_part.print_jobs.create!(person: print.person, printer: print.printer, quantity: quantity,
          expected_on: print.expected_on, taken_at: print.taken_at)
      end

      # Moves some of a print to a new one like it, and returns that.
      def split(print, quantity)
        print.update!(quantity: print.quantity - quantity)
        print.dup.tap { |part_of_it| part_of_it.assign_attributes(quantity: quantity, grams: nil, planned_grams: nil) }
      end
    end
  end
end
