# A buyer's later changes to a recorded purchase: order number, dates,
# tracking, shipping and tax, paid with, note, more receipts, and the price
# paid for each item (the invoice often comes after the items).
#
#   Orders::UpdatePurchase.new(purchase, { expected_on: date }, by: buyer, prices: { line.id => 1299 }).call
#
# Its requests are locked while it saves. A changed order or expected date
# goes on each request's timeline, since the people who asked can see those,
# and so does a changed price, on its item's request; the rest is the
# buyer's business and stays in the audit log. A price that raises a
# request's total past the tolerance sends the lines that rose back for
# re-approval, as Record purchase does, unless they have already arrived.
module Orders
  class UpdatePurchase
    FIELDS = %w[vendor_order_number ordered_on expected_on tracking_url shipping_cents tax_cents payment_method_id note].freeze
    TIMELINE_FIELDS = %w[ordered_on expected_on].freeze

    attr_reader :purchase, :attributes, :by, :receipts, :prices

    # The purchase's error key for a line's price box.
    def self.price_error_key(line)
      :"price_#{line.id}"
    end

    def initialize(purchase, attributes, by:, receipts: [], prices: {})
      @purchase = purchase
      @attributes = attributes.to_h
      @by = by
      @receipts = Array(receipts).compact_blank
      @prices = prices.to_h.transform_keys(&:to_s)
    end

    # Returns whether it saved; the purchase carries the errors otherwise.
    def call
      saved = false
      Purchase.transaction do
        requests = OrderRequest.where(id: purchase.order_lines.select(:order_request_id)).order(:id).lock.to_a
        lines = OrderLine.where(purchase_id: purchase.id).order(:id).to_a
        purchase.assign_attributes(attributes)
        changes = purchase.changes.slice(*TIMELINE_FIELDS).transform_values { |pair| pair.map { |value| value&.iso8601 } }
        valid = purchase.valid?
        next unless prices_valid?(lines) && valid
        next unless purchase.save

        purchase.receipts.attach(receipts) if receipts.any?
        if changes.any?
          requests.each do |order_request|
            order_request.log!(:edited, by: by, changes: changes, comment: "Order from #{purchase.vendor_name}")
          end
        end
        reprice(requests, lines)
        saved = true
      end
      saved
    end

    private

    # Adds a field error for each blank or negative price. The messages are
    # given as text: a price isn't an attribute the purchase can read.
    def prices_valid?(lines)
      valid = true
      lines.each do |line|
        next unless prices.key?(line.id.to_s)

        price = prices[line.id.to_s]
        if price.nil?
          purchase.errors.add(self.class.price_error_key(line), I18n.t("errors.messages.blank"))
          valid = false
        elsif price.negative?
          purchase.errors.add(self.class.price_error_key(line), I18n.t("errors.messages.greater_than_or_equal_to", count: 0))
          valid = false
        end
      end
      valid
    end

    def reprice(requests, lines)
      changed = lines.select { |line| prices.key?(line.id.to_s) && prices[line.id.to_s] != line.actual_unit_price_cents }
      return if changed.empty?

      requests.each do |order_request|
        own = changed.select { |line| line.order_request_id == order_request.id }
        next if own.empty?

        own.each do |line|
          line.remember_cost
          before = line.actual_unit_price_cents
          line.update!(actual_unit_price_cents: prices[line.id.to_s])
          order_request.log!(:edited, by: by, line: line, comment: "Price from #{purchase.vendor_name}",
            changes: { "actual_unit_price_cents" => [ before, line.actual_unit_price_cents ] })
        end
        order_request.order_lines.reset
        # Re-approval puts a line back to ordered, so one already delivered stays as it is.
        order_request.check_price_tolerance(own.select { |line| line.ordered? || line.backordered? || line.needs_reapproval? }, by: by)
      end
    end
  end
end
