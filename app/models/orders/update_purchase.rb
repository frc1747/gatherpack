# A buyer's later changes to a recorded purchase: order number, dates,
# tracking, shipping and tax, paid with, note, more receipts, and the price
# paid for each item (the invoice often comes after the items).
#
#   Orders::UpdatePurchase.new(purchase, { expected_on: date }, by: buyer, prices: { line.id => 1299 }).call
#
# A price is cents, or the text typed in its box ("12.50", "$1,299"); blank
# is nil.
#
# Its requests are locked while it saves. A changed order or expected date
# goes on each request's timeline, since the people who asked can see those,
# and so does a changed price, on its item's request; the rest is the
# buyer's business and stays in the audit log. A price that raises a
# request's total past the tolerance sends the lines that rose back for
# re-approval, as Record purchase does, unless they have already arrived:
# then the price's timeline entry says how far over the approved price it is.
module Orders
  class UpdatePurchase
    FIELDS = %w[vendor_order_number ordered_on expected_on tracking_url shipping_cents tax_cents payment_method_id note].freeze
    TIMELINE_FIELDS = %w[ordered_on expected_on].freeze
    # The most order_lines.actual_unit_price_cents (an integer column) holds.
    MAX_PRICE_CENTS = 2_147_483_647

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
      @prices = prices.to_h.transform_keys(&:to_s).transform_values { |price| price.is_a?(String) ? price.strip.presence : price }
      @cents = {}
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

    # Reads each line's price into cents, adding a field error for one that
    # isn't a number, is negative or too large, or is blank where it would
    # clear a price (a line bought with no price can stay without). The
    # messages are given as text: a price isn't an attribute the purchase
    # can read.
    def prices_valid?(lines)
      valid = true
      lines.each do |line|
        next unless prices.key?(line.id.to_s)

        cents = price_cents(prices[line.id.to_s])
        error =
          if cents == :not_a_number then I18n.t("errors.messages.not_a_number")
          elsif cents.nil? && !line.actual_unit_price_cents.nil? then I18n.t("errors.messages.blank")
          elsif cents&.negative? then I18n.t("errors.messages.greater_than_or_equal_to", count: 0)
          elsif cents && cents > MAX_PRICE_CENTS
            I18n.t("errors.messages.less_than_or_equal_to", count: Money.new(MAX_PRICE_CENTS).format)
          end
        if error
          purchase.errors.add(self.class.price_error_key(line), error)
          valid = false
        else
          @cents[line.id.to_s] = cents
        end
      end
      valid
    end

    # Cents for a price given as cents or as typed text ("12.50", ".99",
    # "$1,200", "-5"), or :not_a_number. Checked before converting, so an exponent
    # can't make it build a huge number.
    def price_cents(price)
      return price if price.nil? || price.is_a?(Integer)

      text = price.to_s.strip.delete("$,")
      return :not_a_number unless text.match?(/\A-?(\d+(\.\d{0,2})?|\.\d{1,2})\z/)

      (text.to_d * 100).round
    end

    def reprice(requests, lines)
      changed = lines.select { |line| @cents.key?(line.id.to_s) && @cents[line.id.to_s] != line.actual_unit_price_cents }
      return if changed.empty?

      requests.each do |order_request|
        own = changed.select { |line| line.order_request_id == order_request.id }
        next if own.empty?

        before = own.to_h do |line|
          line.remember_cost
          [ line.id, line.actual_unit_price_cents ]
        end
        own.each { |line| line.update!(actual_unit_price_cents: @cents[line.id.to_s]) }
        order_request.order_lines.reset
        # Re-approval puts a line back to ordered, so one already delivered
        # stays as it is; its timeline entry says when its rise took the
        # request past the tolerance instead.
        open = own.select { |line| line.ordered? || line.backordered? || line.needs_reapproval? }
        delivered = own.select { |line| line.received? || line.partly_received? || line.problem? }
        over = delivered.any? && over_tolerance?(order_request, order_request.total_cents - open.sum { |line| [ rise(line, before), 0 ].max })
        own.each do |line|
          comment = "Price from #{purchase.vendor_name}"
          if over && delivered.include?(line) && rise(line, before).positive?
            comment += "; over the approved price by #{Money.new(rise(line, before)).format}"
          end
          order_request.log!(:edited, by: by, line: line, comment: comment,
            changes: { "actual_unit_price_cents" => [ before[line.id], line.actual_unit_price_cents ] })
        end
        order_request.check_price_tolerance(open, by: by)
      end
    end

    # Whether a total for the request is past the tolerance over its
    # approved total, as check_price_tolerance reckons it. The total leaves
    # out the rises (not the drops) of lines that go back for re-approval, so a delivered
    # line is only noted when the delivered lines' rises took it there.
    def over_tolerance?(order_request, total_cents)
      approved = order_request.approved_total_cents
      return false if approved.nil?

      total_cents - approved > Orders::Config.price_tolerance.allowance_cents(approved)
    end

    # How much this edit changed the line's cost.
    def rise(line, before)
      (line.actual_unit_price_cents.to_i - before[line.id].to_i) * line.quantity.to_i
    end
  end
end
