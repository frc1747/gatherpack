# The New request and Edit request form (spec §3.16), applied to a request
# through its domain actions: OrderRequest.draft_for for a new one, then
# #edit!, #add_line!, #edit_line! and #remove_line!. Nothing here changes a
# request any other way, so the timeline and approvals follow as they do
# for every other change.
#
# params are the permitted order_request params: the request's own fields
# and lines, a hash of item fields keyed by a number the form chose. An
# item's store comes as vendor_choice: a vendor id, "other" (with
# other_vendor_name) or "not_sure". Its price comes in currency units as
# estimated_unit_price. A link without a scheme ("shop.example/part") is
# taken as https. item_type and item_id link the item to what a line entry
# extension picked; item_type must be one of Orders.line_item_types.
#
# A due date that can't be used (#due_error) refuses the form like any other
# error. With keep_draft: true, as the form's own screen asks, a draft saves
# everything but that date, and the screen shows #due_error with it.
module Orders
  class RequestForm
    REQUEST_FIELDS = %w[purpose needed_by asap team_id funding_source_id].freeze
    LINE_FIELDS = %w[
      description url quantity other_vendor_reason vendor_part_number manufacturer manufacturer_part_number
      unit units_per note
    ].freeze
    # Fields that make an item worth saving; a new item with none of them is
    # an empty form the requester hasn't touched.
    CONTENT_FIELDS = %w[
      description url other_vendor_name vendor_part_number manufacturer manufacturer_part_number
      unit units_per estimated_unit_price note
    ].freeze

    # One item on the form: its key, the line it edits (new or saved) and
    # whether the requester removed it.
    Entry = Struct.new(:key, :line, :attributes, :photo, :remove, keyword_init: true)

    attr_reader :order_request, :errors, :due_error, :entries, :line_ids, :removed_keys

    # "shop.example/part" → "https://shop.example/part". Anything with a
    # scheme is left for OrderLine to accept or refuse.
    def self.normalize_url(url)
      return url if url.blank? || url.match?(%r{\A[a-z][a-z0-9+.-]*:}i)

      host = url.split("/", 2).first
      host.include?(".") ? "https://#{url}" : url
    end

    def initialize(order_request, by:, params:, keep_draft: false)
      @order_request = order_request
      @by = by
      @params = params.to_h.deep_stringify_keys
      @keep_draft = keep_draft && (order_request.new_record? || order_request.draft?)
      @due_error = find_due_error
      @errors = []
      @line_ids = {}
      @removed_keys = []
    end

    # Saves the form, all or nothing. Returns false with #errors set when a
    # field or the request's state doesn't allow it.
    def save
      @entries = build_entries
      errors << due_error if due_error && !@keep_draft
      check_entries
      return false if errors.any?

      OrderRequest.transaction do
        order_request.new_record? ? create_draft : apply_changes
      end
      true
    rescue Orders::Refused => e
      errors << e.message
      false
    rescue ActiveRecord::RecordInvalid => e
      errors.concat(e.record.errors.full_messages)
      false
    end

    # A new request with nothing filled in yet, which autosave doesn't keep.
    def blank?
      @entries ||= build_entries
      order_request.new_record? && entries.none? &&
        request_attributes.values_at("purpose", "needed_by", "asap").all?(&:blank?)
    end

    # The items to show again when saving failed: the requester's values,
    # with removed ones kept (hidden) so the next save removes them.
    def display_lines
      (@entries || build_entries).map { |entry| [ entry.key, entry.line, entry.remove ] }
    end

    # Puts what was typed for the request on order_request without saving
    # it, to show the form again. A team or funding source comes back only
    # if the form could have offered it, so posting an id shows nothing new.
    def show_typed(order_request)
      typed = typed_attributes
      order_request.assign_attributes(typed.slice("purpose", "needed_by", "asap"))
      team = Team.find_by(id: typed["team_id"]) if Orders::Access.new(order_request.requested_by).may_request_for?(typed["team_id"])
      order_request.team = team if team
      return unless typed.key?("funding_source_id") && Orders::Access.for(@by).sets_funding?(order_request)

      source = FundingSource.active.find_by(id: typed["funding_source_id"])
      order_request.funding_source = source if typed["funding_source_id"].nil? || source&.usable_by?(order_request.team)
    end

    private

    def create_draft
      attributes = request_attributes
      team = Team.find_by(id: attributes.delete("team_id")) || order_request.team
      funding_source_id = attributes.delete("funding_source_id")
      lines = entries.reject(&:remove).map { |entry| entry.attributes.merge(photo_attributes(entry)) }

      draft = OrderRequest.draft_for(person: @by, team: team, lines: lines, **attributes.symbolize_keys)
      draft.order_lines.reload.zip(entries.reject(&:remove)) { |line, entry| line_ids[entry.key] = line.id }
      draft.edit!({ "funding_source_id" => funding_source_id }, by: @by) if funding_source_id.present?
      @order_request = draft
    end

    def apply_changes
      attributes = request_attributes
      order_request.edit!(attributes, by: @by) if attributes.any?

      entries.each do |entry|
        if entry.remove
          order_request.remove_line!(entry.line, by: @by) if entry.line.persisted?
          removed_keys << entry.key
        elsif entry.line.persisted?
          line = order_request.edit_line!(entry.line, entry.attributes, by: @by)
          attach_photo(line, entry.photo) if entry.photo
          line_ids[entry.key] = line.id
        else
          line = order_request.add_line!(entry.attributes.merge(photo_attributes(entry)), by: @by)
          line_ids[entry.key] = line.id
        end
      end
    end

    # A new photo on a saved item. Outside a draft it's in the timeline.
    def attach_photo(line, photo)
      order_request.locked do
        line.photo.attach(photo)
        order_request.log!(:edited, by: @by, line: line, changes: { "photo" => [ nil, "added" ] }) unless order_request.draft?
      end
    end

    def photo_attributes(entry)
      entry.photo ? { "photo" => entry.photo } : {}
    end

    # What to save: as typed, less a due date a draft is kept without.
    def request_attributes
      due_error ? typed_attributes.except("needed_by") : typed_attributes
    end

    # A date the request already has isn't refused here for having passed:
    # sending checks that.
    def find_due_error
      typed = @params["needed_by"].to_s.strip
      return if typed.empty?

      date = OrderRequest.type_for_attribute(:needed_by).cast(typed)
      OrderRequest.due_error(date) unless date && date == order_request.needed_by
    end

    def typed_attributes
      attributes = @params.slice(*REQUEST_FIELDS).transform_values { |value| value.to_s.strip.presence }
      attributes.delete("team_id") if attributes["team_id"].nil?
      attributes["asap"] = ActiveModel::Type::Boolean.new.cast(attributes["asap"]) || false if attributes.key?("asap")
      attributes
    end

    def build_entries
      lines_params = @params["lines"] || {}
      lines_params.sort_by { |key, _| key.to_i }.filter_map do |key, values|
        values = values.to_h.stringify_keys
        remove = ActiveModel::Type::Boolean.new.cast(values["_destroy"])
        photo = values["photo"].presence if values["photo"].respond_to?(:original_filename)
        next if values["id"].blank? && (remove || (photo.nil? && values.slice(*CONTENT_FIELDS).values.all?(&:blank?)))

        line = values["id"].present? ? order_request.order_lines.find(values["id"]) : OrderLine.new
        attributes = line_attributes(values)
        # An item already linked comes back unchanged with the form.
        if line.persisted? && values["item_type"].to_s == line.item_type.to_s && values["item_id"].to_s == line.item_id.to_s
          attributes.except!("item_type", "item_id")
        end
        Entry.new(key: key.to_s, line: line, attributes: attributes, photo: photo, remove: remove)
      end
    end

    # Checks each item before anything is saved, so an error names its item.
    def check_entries
      entries.reject(&:remove).each_with_index do |entry, index|
        price = entry.attributes["estimated_unit_price_cents"]
        if (message = Orders.price_error(price))
          errors << "Item #{index + 1}: the price #{price == :not_a_number ? "isn't a number" : message}"
          entry.attributes.delete("estimated_unit_price_cents")
        end
        if entry.attributes["item_type"] == :invalid
          errors << "Item #{index + 1}: that item can't be linked here"
          entry.attributes.delete("item_type")
          entry.attributes.delete("item_id")
        end
        entry.line.assign_attributes(entry.attributes)
        entry.line.valid?
        # A new item joins its request when it's saved.
        entry.line.errors.delete(:order_request) if entry.line.new_record?
        next if entry.line.errors.empty?

        entry.line.errors.full_messages.each { |message| errors << "Item #{index + 1}: #{message}" }
      end
    end

    def line_attributes(values)
      attributes = values.slice(*LINE_FIELDS).transform_values { |value| value.to_s.strip.presence }
      attributes["quantity"] ||= 1 if values.key?("quantity")
      attributes["url"] = self.class.normalize_url(attributes["url"]) if attributes["url"]
      attributes.merge!(vendor_attributes(values)) if values.key?("vendor_choice")
      attributes["estimated_unit_price_cents"] = Orders.price_cents(values["estimated_unit_price"].to_s) if values.key?("estimated_unit_price")
      attributes.merge!(item_attributes(values)) if values.key?("item_type")
      attributes
    end

    # A blank item_type unlinks the item; a type no extension registered is
    # refused, so a posted class name is never looked up.
    def item_attributes(values)
      type = values["item_type"].to_s.strip
      return { "item_type" => nil, "item_id" => nil } if type.empty? || values["item_id"].blank?
      return { "item_type" => :invalid } unless Orders.line_item_types.include?(type)

      item = type.safe_constantize&.find_by(id: values["item_id"])
      item ? { "item_type" => item.class.polymorphic_name, "item_id" => item.id } : { "item_type" => :invalid }
    end

    def vendor_attributes(values)
      case values["vendor_choice"].to_s
      when "other"
        { "vendor_id" => nil, "other_vendor_name" => values["other_vendor_name"].to_s.strip.presence }
      when "", "not_sure"
        { "vendor_id" => nil, "other_vendor_name" => nil }
      else
        { "vendor_id" => Vendor.find_by(id: values["vendor_choice"])&.id, "other_vendor_name" => nil }
      end
    end
  end
end
