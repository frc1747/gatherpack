# Order requests: what members ask to have bought, its approval, purchase
# and delivery. This module holds the settings readers, the seams other
# features attach to, and the notifications the models send.
#
# Seams. Register from a config.to_prepare block, as features do with
# GatherPack::Features, so the registrations come back after a development
# reload:
#
#   Rails.application.config.to_prepare do
#     # Fields added to the receive dialog for a line (rendered with the
#     # locals line: and form:), and a callable run with the saved delivery
#     # and the submitted params.
#     Orders.receiving_extensions.register(:my_feature, partial: "my_feature/receive_fields",
#       after_receive: ->(delivery, params) { ... })
#
#     # A picker above the line form on New request (rendered with the
#     # locals order_request: and viewer:). The picker fills the line's
#     # fields itself: each item on the form is a [data-order-line] element
#     # whose fields are named order_request[lines][KEY][field] and carry
#     # data-field="field" (url, description, quantity, vendor_choice,
#     # vendor_part_number, item_type, item_id, ...). item_types: lists the
#     # classes the picker links (item_type is refused for any other), and
#     # attributes: turns a picked record into line attributes for code that
#     # starts a request (OrderRequest.draft_for).
#     Orders.line_entry_extensions.register(:my_feature, partial: "my_feature/line_picker",
#       item_types: [ "MyItem" ], attributes: ->(record) { { description: record.name, item: record } })
#   end
#
# Registering the same key again replaces the earlier entry.
#
# Notifications:
#
#   order_request_changed.gatherpack  order_request:, from:, to: (status names)
#   order_line_received.gatherpack    order_line:, delivery:, quantity:,
#                                     condition: ("good" or the problem
#                                     kind's key), problem_kind: (nil when
#                                     good), person:
module Orders
  # The Setup page heading orders' buttons go under, shared with inventory.
  SETUP_SECTION = "Orders and Inventory".freeze

  # The most an item's price column (an integer, in cents) holds.
  MAX_PRICE_CENTS = 2_147_483_647
  # What a price box may hold, outer spaces aside: "12.50", ".99", "-5",
  # "$1,299.50". A comma only separates thousands, and a "$" comes first or
  # right after the "-".
  PRICE_PATTERN = /\A(?<sign>-?)\s*\$?\s*(?<amount>(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d{0,2})?|\.\d{1,2})\z/

  # A domain action that isn't allowed in the request's current state, or
  # by this person. The message is fit to show.
  class Refused < StandardError; end

  STATUS_CHANGED_EVENTS = {
    "submitted" => "order_requests - submitted",
    "approved" => "order_requests - approved",
    "declined" => "order_requests - declined"
  }.freeze

  LINE_STATUS_EVENTS = {
    "ordered" => "order_lines - ordered",
    "backordered" => "order_lines - backordered",
    "received" => "order_lines - received",
    "problem" => "order_lines - problem"
  }.freeze

  HOOK_TARGETS = %w[vendors funding_sources order_requests order_lines order_approvals purchases order_deliveries].freeze
  HOOK_EVENTS = (STATUS_CHANGED_EVENTS.values + LINE_STATUS_EVENTS.values).freeze

  class Extensions
    Entry = Struct.new(:key, :partial, :callback, :item_types, keyword_init: true)

    def initialize(callback_name)
      @callback_name = callback_name
      reset!
    end

    def register(key, partial: nil, **options)
      @entries[key.to_sym] = Entry.new(key: key.to_sym, partial: partial, callback: options[@callback_name],
        item_types: Array(options[:item_types]).map(&:to_s))
    end

    def unregister(key)
      @entries.delete(key.to_sym)
    end

    def all
      @entries.values
    end

    def any?
      @entries.any?
    end

    def reset!
      @entries = {}
    end
  end

  def self.receiving_extensions
    @receiving_extensions ||= Extensions.new(:after_receive)
  end

  def self.line_entry_extensions
    @line_entry_extensions ||= Extensions.new(:attributes)
  end

  # The classes a line entry extension may link a line to (item_type).
  def self.line_item_types
    line_entry_extensions.all.flat_map(&:item_types).uniq
  end

  # A price typed in a box, or already in cents, as cents: nil when blank,
  # or :not_a_number, :negative or :too_big. Text is checked before it is
  # converted, so an exponent ("1e900000000") can't tie up the server.
  def self.price_cents(price)
    return if price.blank?

    cents = price
    unless price.is_a?(Integer)
      match = PRICE_PATTERN.match(price.to_s.strip)
      return :not_a_number unless match

      cents = (BigDecimal("#{match[:sign]}#{match[:amount].delete(",")}") * 100).round
    end
    if cents.negative? then :negative
    elsif cents > MAX_PRICE_CENTS then :too_big
    else cents
    end
  end

  # What the problem price_cents found is told, after the box's name; nil
  # for a price that is fine.
  def self.price_error(cents)
    case cents
    when :not_a_number then I18n.t("errors.messages.not_a_number")
    when :negative then I18n.t("errors.messages.greater_than_or_equal_to", count: 0)
    when :too_big then price_too_big
    end
  end

  # What a price over MAX_PRICE_CENTS is told, after the box's name.
  def self.price_too_big
    I18n.t("errors.messages.less_than_or_equal_to", count: Money.new(MAX_PRICE_CENTS).format)
  end

  # When a request is due, for the middle of a notice's sentence: "ASAP, due
  # by Tue Jan 6", or "no due date" for one sent before a date was needed.
  def self.due_text(order_request)
    due = order_request.needed_by ? "due by #{order_request.needed_by.strftime("%a %b %-d")}" : "no due date"
    order_request.asap? ? "ASAP, #{due}" : due
  end

  def self.enabled?
    GatherPack::Features.enabled?(:orders)
  end

  # Runs every receiving extension's callback for a saved delivery.
  def self.after_receive(delivery, params = {})
    receiving_extensions.all.each { |entry| entry.callback&.call(delivery, params) }
  end

  def self.request_changed(order_request, from, to)
    ActiveSupport::Notifications.instrument("order_request_changed.gatherpack", order_request: order_request, from: from, to: to)
  end

  def self.line_received(delivery)
    ActiveSupport::Notifications.instrument("order_line_received.gatherpack",
      order_line: delivery.order_line, delivery: delivery, quantity: delivery.quantity,
      condition: delivery.condition, problem_kind: delivery.delivery_problem_kind, person: delivery.received_by)
  end

  def self.run_hooks(event, record)
    Hook.where(event: event).each { |hook| hook.run(record) }
  end
end
