# The 3D print request form, saved through PrintQueue::Actions. params:
#
#   title, purpose, needed_by
#   needed_by_pick  the quick pick: a date, "" (no rush) or "pick" (needed_by)
#   parts           { part id => PrintPart::EDITABLE_FIELDS, plus file (its
#                     model) and extras (files to go with it) }
#   files           uploads, each of which becomes a part
#   link            { url, name } of a part kept online
#
# What was typed is saved all or nothing. Files are then added one by one, so
# one that's refused doesn't lose the others. The page's script uploads each
# file on its own instead; they come this way when there's no script.
module PrintQueue
  class RequestForm
    attr_reader :print_request, :errors

    def initialize(print_request, by:, params:)
      @print_request = print_request
      @by = by
      @params = params.to_h.deep_stringify_keys
      @errors = []
    end

    # False, with #errors, when anything was refused.
    def save
      save_fields
      add_files if errors.empty?
      errors.empty?
    end

    # The parts, holding what was typed when saving was refused.
    def parts
      @parts ||= print_request.print_parts.to_a
    end

    private

    def save_fields
      PrintRequest.transaction do
        save_request
        save_parts
        raise ActiveRecord::Rollback if errors.any?
      end
      @parts = nil if errors.empty?
    end

    def save_request
      attempt do
        if print_request.new_record?
          @print_request = PrintQueue::Actions.start_draft(by: @by, attributes: request_attributes)
        else
          PrintQueue::Actions.edit(print_request, request_attributes, by: @by)
        end
      end
      print_request.assign_attributes(request_attributes) if errors.any?
    end

    def save_parts
      refused = errors.any?
      parts.each do |part|
        values = part_params(part).slice(*PrintPart::EDITABLE_FIELDS)
        next if values.empty?

        if refused
          part.assign_attributes(values)
        else
          attempt(part.name) { PrintQueue::Actions.edit_part(part, values, by: @by) }
        end
      end
    end

    def add_files
      Array(@params["files"]).select { |upload| upload?(upload) }.each do |upload|
        attempt(upload.original_filename) { PrintQueue::Actions.add_part(print_request, {}, by: @by, upload: upload) }
      end
      parts.each { |part| add_part_files(part, part_params(part)) }
      link = @params["link"].to_h
      attempt("The link") { PrintQueue::Actions.add_part(print_request, link.slice("url", "name"), by: @by) } if link["url"].present?
      @parts = nil
    end

    def add_part_files(part, values)
      # A new version of a sent part's file is added on the request page,
      # which asks about the ones already printed.
      if upload?(values["file"]) && (print_request.draft? || !part.current_file&.stored?)
        attempt(part.name) { PrintQueue::Actions.replace_file(part, values["file"], by: @by) }
      end
      Array(values["extras"]).select { |upload| upload?(upload) }.each do |upload|
        attempt(upload.original_filename) { PrintQueue::Actions.add_file(part, upload, by: @by) }
      end
    end

    def request_attributes
      @request_attributes ||= @params.slice(*PrintRequest::EDITABLE_FIELDS).tap do |attributes|
        pick = @params["needed_by_pick"]
        attributes["needed_by"] = pick unless pick.nil? || pick == "pick"
      end
    end

    def part_params(part)
      @params.dig("parts", part.id).to_h
    end

    def upload?(value)
      value.respond_to?(:original_filename)
    end

    def attempt(name = nil)
      yield
    rescue PrintQueue::Refused => e
      errors << [ name, e.message ].compact.join(": ")
    end
  end
end
