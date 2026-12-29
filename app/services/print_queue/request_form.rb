# The 3D print request form, saved through PrintQueue::Actions. params:
#
#   title, purpose, needed_by
#   needed_by_pick  the quick pick: a date, "" (no rush) or "pick" (needed_by)
#   parts           { part id => PrintPart::EDITABLE_FIELDS, plus file (its
#                     model) and extras (files to go with it) }
#   files           uploads, each of which becomes a part
#   link            { url, name } of a part kept online
#
# What was typed is saved all or nothing. Files are added one by one, so one
# that's refused doesn't lose the others. The page's script uploads each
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
      if print_request.new_record? || print_request.draft?
        add_files if save_fields
      else
        # Files first: lowering a quantity can finish a request, and then
        # nothing more can be added.
        add_files
        save_fields
      end
      errors.empty?
    end

    # The parts, holding what was typed when saving was refused.
    def parts
      @parts ||= print_request.print_parts.to_a
    end

    private

    # Whether the fields were saved, whatever became of the files.
    def save_fields
      refused = false
      PrintRequest.transaction do
        refused = !save_request
        refused |= !save_parts(assign_only: refused)
        raise ActiveRecord::Rollback if refused
      end
      @parts = nil unless refused
      !refused
    end

    def save_request
      saved = attempt do
        if print_request.new_record?
          @print_request = PrintQueue::Actions.start_draft(by: @by, attributes: request_attributes)
        else
          PrintQueue::Actions.edit(print_request, request_attributes, by: @by)
        end
      end
      print_request.assign_attributes(request_attributes) unless saved
      saved
    end

    # Only the parts that changed: the form sends every field of every part.
    # Those asked for fewer times go last, as that can finish the request.
    def save_parts(assign_only:)
      changed = parts.filter_map do |part|
        values = part_params(part).slice(*PrintPart::EDITABLE_FIELDS)
        name, quantity = part.name, part.quantity
        part.assign_attributes(values)
        [ part, name, values, part.quantity.to_i < quantity ] if part.changed?
      end
      return true if assign_only

      fewer, others = changed.partition(&:last)
      (others + fewer).map do |part, name, values, _|
        attempt(name) { PrintQueue::Actions.edit_part(part, values, by: @by) }
      end.all?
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
      @request_attributes ||= typed(@params).slice(*PrintRequest::EDITABLE_FIELDS).tap do |attributes|
        pick = @params["needed_by_pick"]
        attributes["needed_by"] = pick.presence unless pick.nil? || pick == "pick"
      end
    end

    def part_params(part)
      typed(@params.dig("parts", part.id).to_h)
    end

    # A box left empty is no change from nothing.
    def typed(values)
      values.transform_values { |value| value.is_a?(String) ? value.presence : value }
    end

    def upload?(value)
      value.respond_to?(:original_filename)
    end

    # Whether it was allowed; if not, why joins the errors.
    def attempt(name = nil)
      yield
      true
    rescue PrintQueue::Refused => e
      errors << [ name, e.message ].compact.join(": ")
      false
    end
  end
end
