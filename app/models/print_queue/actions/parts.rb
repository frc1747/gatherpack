# Actions on a request's parts and their files, all by the requester until
# the request is over. Anyone with a print of a changed part is named in the
# timeline entry (PrintRequestEvent#prints), so they can be told.
module PrintQueue
  module Actions
    module Parts
      # What a part's columns are called in the timeline, which keeps the
      # names of the rows they point at.
      LIST_FIELDS = { "print_material_id" => PrintMaterial, "print_color_id" => PrintColor, "print_strength_id" => PrintStrength }.freeze
      private_constant :LIST_FIELDS

      # Adds a part, from a file (named after it) or a link. attributes:
      # PrintPart::EDITABLE_FIELDS.
      def add_part(print_request, attributes = {}, by:, upload: nil)
        filename = check_model(upload) if upload
        attributes = attributes.to_h.stringify_keys.slice(*PrintPart::EDITABLE_FIELDS)
        attributes["name"] = attributes["name"].presence || (filename && File.basename(filename, ".*"))
        change(print_request) do
          check_editable(print_request, by)
          refuse("A request can have #{PrintRequest::MAX_PARTS} parts.") if print_request.print_parts.count >= PrintRequest::MAX_PARTS

          part = print_request.print_parts.create!(attributes.merge("position" => (print_request.print_parts.maximum(:position) || -1) + 1))
          store_file(part, upload, filename, kind: :model, version: 1, by: by) if upload
          unless print_request.draft?
            refuse("Add a file or a link for #{part.name}.") unless part.design?
            log(print_request, :edited, by: by, part: part, changes: { "added" => part.name })
          end
          part
        end
      end

      def edit_part(part, attributes, by:)
        print_request = part.print_request
        change(print_request) do
          check_editable(print_request, by)
          part.reload
          part.assign_attributes(attributes.to_h.stringify_keys.slice(*PrintPart::EDITABLE_FIELDS))
          check_quantity(part)
          changes = recorded_changes(part)
          # A design with no file here is fixed by giving its new link. With
          # nothing left to print there's no fix to wait for.
          fixed = part.url_changed? && !part.current_file&.stored? && part.design?
          part.waiting_for_file = false if fixed || part.still_to_print.zero?
          # One already printed needs no file, which may have been cleared.
          # But its link can't be taken away: a print may still come back.
          needs_design = part.still_to_print.positive? || part.url_changed?
          part.save!
          unless print_request.draft?
            refuse("Add a file or a link for #{part.name}.") if needs_design && !part.design? && !part.waiting_for_file?
            log(print_request, :edited, by: by, part: part, prints: part.print_jobs.in_hand.to_a, changes: changes) if changes.any?
            finish_if_done(print_request, by: by)
          end
          part
        end
      end

      # Takes a part off the request, unless someone has printed it or is
      # going to.
      def remove_part(part, by:)
        print_request = part.print_request
        change(print_request) do
          check_editable(print_request, by)
          part.reload
          refuse("Someone has already taken #{part.name}, so it can't be removed.") unless part.print_jobs.all?(&:given_back?)
          # The filament report counts it, even for a print that failed.
          refuse("Someone already used filament on #{part.name}, so it can't be removed.") if part.print_jobs.any? { |print| print.grams.to_f.positive? }
          refuse("A request needs at least one part. Cancel the request instead.") if !print_request.draft? && print_request.print_parts.one?

          part.destroy!
          if print_request.draft?
            # Leaves a date, so a draft someone is working on isn't cleared.
            print_request.touch
          else
            log(print_request, :edited, by: by, changes: { "removed" => part.name })
            finish_if_done(print_request, by: by)
          end
          print_request
        end
      end

      # Adds a file to a part: its model when it has none, or an extra.
      def add_file(part, upload, by:)
        kind, filename = check_file(upload)
        print_request = part.print_request
        change(print_request) do
          check_editable(print_request, by)
          part.reload
          refuse("#{part.name} already has a file. Replace it instead.") if kind == :model && part.current_file
          check_room(part)

          file = store_file(part, upload, filename, kind: kind, version: 1, by: by)
          part.update!(waiting_for_file: false) if kind == :model
          log(print_request, :file_added, by: by, part: part, prints: part.print_jobs.in_hand.to_a, changes: { "filename" => file.filename }) unless print_request.draft?
          file
        end
      end

      # Adds a new version of a part's model. reprint: true puts everything
      # printed from the old one, or printing now, back in the queue.
      def replace_file(part, upload, by:, reprint: false)
        filename = check_model(upload)
        reprint = on?(reprint)
        print_request = part.print_request
        change(print_request) do
          check_editable(print_request, by)
          part.reload
          before = part.current_file
          check_room(part) if before.nil?
          # Nobody has seen a draft's files, so it keeps only the latest.
          before.destroy! if before && print_request.draft?
          version = print_request.draft? || before.nil? ? 1 : before.version + 1
          affected = part.print_jobs.in_hand.to_a
          affected |= reject_for_reprint(part, version) if reprint
          part.print_files.reset
          file = store_file(part, upload, filename, kind: :model, version: version, by: by)
          part.update!(waiting_for_file: false)
          unless print_request.draft?
            log(print_request, :file_replaced, by: by, part: part, prints: affected,
              changes: { "version" => [ before&.version, version ], "filename" => [ before&.filename, file.filename ], "reprint" => reprint })
          end
          file
        end
      end

      # Takes an extra file off a part, or any file off a draft.
      def remove_file(file, by:)
        part = file.print_part
        print_request = part.print_request
        change(print_request) do
          check_editable(print_request, by)
          file.reload
          refuse("Replace the file instead, so there's always one to print.") if file.kind_model? && !print_request.draft?

          file.destroy!
          if print_request.draft?
            print_request.touch # as in remove_part
          else
            log(print_request, :file_removed, by: by, part: part, changes: { "filename" => file.filename })
          end
          part
        end
      end

      private

      # Old versions of the model don't count.
      def check_room(part)
        current = part.extra_files.size + (part.current_file ? 1 : 0)
        refuse("A part can have #{PrintPart::MAX_FILES} files.") if current >= PrintPart::MAX_FILES
      end

      # [kind, name]: the name is cleaned here, so the one that was checked
      # is the one that's stored.
      def check_file(upload)
        refuse("Choose a file.") unless upload.respond_to?(:original_filename) && upload.respond_to?(:read)

        filename = PrintFile.clean_name(upload.original_filename)
        result = PrintQueue::FileCheck.call(upload, filename)
        refuse(result) if result.is_a?(String)
        [ result, filename ]
      end

      # The file's name, once it's known to be a model.
      def check_model(upload)
        kind, filename = check_file(upload)
        refuse("Upload an STL, 3MF or STEP file.") unless kind == :model
        filename
      end

      # Stored as plain bytes, and marked as identified so Active Storage
      # doesn't guess a type for it.
      def store_file(part, upload, name, kind:, version:, by:)
        file = part.print_files.build(kind: kind, version: version, filename: name, byte_size: upload.size, uploaded_by: by)
        file.file.attach(io: upload.respond_to?(:tempfile) ? upload.tempfile : upload, filename: name,
          content_type: PrintFile::CONTENT_TYPE, identify: false)
        file.save!
        file
      end

      def copy_file(file, part, by:)
        copy = part.print_files.build(file.slice(:kind, :filename, :byte_size, :size_x, :size_y, :size_z).merge(version: 1, uploaded_by: by))
        copy.file.attach(file.file.blob)
        copy.save!
      end

      def check_quantity(part)
        taken = part.taken_quantity
        return if part.quantity.to_i >= taken

        refuse("#{taken} of #{part.name} #{taken == 1 ? "is" : "are"} already taken, so it can't be fewer than that.")
      end

      def recorded_changes(part)
        part.changes.slice(*PrintPart::EDITABLE_FIELDS).to_h do |field, pair|
          list = LIST_FIELDS[field]
          next [ field, pair.map(&:as_json) ] if list.nil?

          names = list.where(id: pair.compact).pluck(:id, :name).to_h
          [ field.delete_suffix("_id"), pair.map { |id| names[id] } ]
        end
      end

      def reject_for_reprint(part, version)
        prints = part.print_jobs.where(status: %i[printing printed ready collected]).to_a
        prints.each { |print| print.update!(status: :rejected, rejected_at: Time.current, note: "Replaced by version #{version}") }
      end
    end
  end
end
