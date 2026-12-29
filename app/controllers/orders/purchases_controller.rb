module Orders
  # Buyers' screens (spec §3.4, §3.5): the To buy queue, recording a
  # purchase, and the purchases themselves. Someone who sees a purchase
  # only through one of its requests gets its vendor, date and status, and
  # their own items.
  class PurchasesController < BaseController
    include RequesterLinks

    PURCHASE_FIELDS = %i[vendor_order_number ordered_on expected_on tracking_url shipping tax payment_method_id note].freeze

    before_action :set_purchase, only: %i[show edit update make_vendor]

    # GET /orders/purchases
    # status=mine (or mine=1) limits them to the viewer's own purchases;
    # status=not_in_ledger (or not_in_ledger=1) to those without an entry.
    def index
      authorize Purchase
      @filter = purchases_filter
      @purchases = policy_scope(Purchase).includes(:vendor, :buyer, order_lines: :order_request)
        .order(Purchase.arel_table[:ordered_on].desc.nulls_last, created_at: :desc)
      @purchases = @purchases.where(buyer: current_user.person) if @filter == "mine"
      @purchases = @purchases.where(ledger_entry_id: nil) if @filter == "not_in_ledger"
      @purchases = @purchases.page(params[:page])
    end

    # GET /orders/purchases/1
    def show
      purchase_policy = policy(@purchase)
      @full = purchase_policy.full?
      @lines = purchase_policy.visible_lines.sort_by { |line| [ line.order_request.display_title, line.position.to_i ] }
      link_line_requesters(@lines)
    end

    # GET /orders/purchases/to_buy
    # requested_by_id= limits them to one person's items.
    def to_buy
      authorize Purchase, :create?
      queue = Orders::ToBuy.new(current_user.person)
      @requesters = queue.lines.map { |line| line.order_request.requested_by }.uniq
        .sort_by { |person| person.identifier_name.downcase }
      @requested_by_id = params[:requested_by_id].presence_in(@requesters.map(&:id))
      link_requesters(@requesters.map(&:id))
      @groups = requested_by(queue.groups, @requested_by_id)
    end

    # GET /orders/purchases/new?line_ids[]=…
    def new
      authorize Purchase, :create?
      @group = Orders::ToBuy.new(current_user.person).selection(params[:line_ids])
      link_line_requesters(@group.lines)
      Orders::Lists.seed!
      @purchase = Purchase.new(ordered_on: Date.current, payment_method: PaymentMethod.active.ordered.first)
    end

    # POST /orders/purchases
    def create
      authorize Purchase, :create?
      @group = Orders::ToBuy.new(current_user.person).selection(params[:line_ids])
      @purchase = Purchase.new(purchase_attributes)
      vendor, other_vendor_name = chosen_vendor
      ledger = ledger_choice
      purchase = Orders::RecordPurchase.new(buyer: current_user.person, lines: @group.lines, vendor: vendor,
        other_vendor_name: other_vendor_name, prices: line_prices, attributes: purchase_attributes,
        receipts: params.dig(:purchase, :receipts)).call
      notice = recorded_notice(purchase)
      if ledger
        # After the purchase commits, so its receipts are stored and can be
        # copied to the entry.
        begin
          Orders::RecordInLedger.new(purchase, ledger: ledger, by: current_user.person).call
        rescue Orders::Refused => e
          return redirect_to orders_purchase_path(purchase), notice: notice, alert: e.message
        end
      end
      redirect_to orders_purchase_path(purchase), notice: notice
    rescue ActiveRecord::RecordInvalid => e
      @price_errors = price_errors(e.record)
      @errors = record_errors(e.record)
      link_line_requesters(@group.lines)
      render :new, status: :unprocessable_content
    end

    # GET /orders/purchases/1/edit
    def edit
    end

    # PATCH /orders/purchases/1
    def update
      if Orders::UpdatePurchase.new(@purchase, purchase_attributes, by: current_user.person,
          receipts: params.dig(:purchase, :receipts), prices: edited_prices).call
        redirect_to orders_purchase_path(@purchase), notice: "Order updated."
      else
        render :edit, status: :unprocessable_content
      end
    end

    # POST /orders/purchases/1/make_vendor
    # Turns the purchase's "Other store" name into a vendor record.
    def make_vendor
      authorize Vendor, :create?
      vendor = Orders::VendorFromPurchase.new(@purchase, by: current_user.person).call
      redirect_to orders_purchase_path(@purchase), notice: "#{vendor.name} is now a vendor."
    end

    private

    # The groups with only the person's items, leaving out the emptied ones.
    def requested_by(groups, person_id)
      return groups if person_id.nil?

      groups.filter_map do |group|
        lines = group.lines.select { |line| line.order_request.requested_by_id == person_id }
        Orders::ToBuy::Group.new(**group.to_h.merge(lines: lines)) if lines.any?
      end
    end

    def link_line_requesters(lines)
      link_requesters(lines.map { |line| line.order_request.requested_by_id })
    end

    def purchases_filter
      filter = params[:status].presence
      filter ||= "mine" if params[:mine].present?
      filter ||= "not_in_ledger" if params[:not_in_ledger].present?
      filter = nil if filter == "not_in_ledger" && !Orders::LedgerRecording.ledger_on?
      filter if filter.in?(%w[mine not_in_ledger])
    end

    def set_purchase
      @purchase = policy_scope(Purchase).includes(:vendor, :buyer, order_lines: [ :vendor, { order_request: %i[team requested_by] } ])
        .find(params[:id])
      authorize @purchase, action_name == "make_vendor" ? :update? : nil
    end

    def purchase_attributes
      attributes = params.fetch(:purchase, {}).permit(*PURCHASE_FIELDS).to_h
      %w[shipping tax].each { |field| attributes[field] = "0" if attributes.key?(field) && attributes[field].blank? }
      if attributes.key?("payment_method_id")
        method = payment_method_choice(attributes["payment_method_id"])
        if method.nil? && attributes["payment_method_id"].present?
          attributes.delete("payment_method_id")
        else
          # Whoever paid with their own money is the buyer, not whoever edits it later.
          attributes["reimburse_to_id"] = method&.reimburse ? (@purchase&.buyer_id || current_user.person.id) : nil
        end
      end
      attributes
    end

    # The vendor for the ticked items: their own, or for "Not sure" items the
    # one the buyer names here.
    def chosen_vendor
      case @group.key
      when :vendor then [ @group.vendor, nil ]
      when :other then [ nil, @group.other_vendor_name ]
      else
        vendor_id = params.dig(:purchase, :vendor_id).presence
        vendor_id ? [ policy_scope(Vendor).active.find(vendor_id), nil ] : [ nil, params.dig(:purchase, :other_vendor_name) ]
      end
    end

    # { line id => text } for the prices typed in; Orders::RecordPurchase
    # reads the text, refuses what isn't a price and keeps the estimate for
    # a blank one.
    def line_prices
      params.fetch(:prices, {}).permit(@group.lines.map(&:id)).to_h.transform_values(&:to_s)
    end

    # { line id => message } for the price boxes Record purchase refused.
    def price_errors(record)
      @group.lines.filter_map do |line|
        messages = record.errors[Orders::UpdatePurchase.price_error_key(line)]
        [ line.id, "Price each #{messages.to_sentence}" ] if messages.any?
      end.to_h
    end

    # The messages above the form, naming the item each one is about.
    def record_errors(record)
      keys = @group.lines.map { |line| Orders::UpdatePurchase.price_error_key(line) }
      prefix = record.is_a?(OrderLine) ? "#{record.display_name}: " : ""
      others = record.errors.reject { |error| keys.include?(error.attribute) }.map { |error| prefix + error.full_message }
      others + @group.lines.filter_map { |line| "#{line.display_name}: #{@price_errors[line.id]}" if @price_errors[line.id] }
    end

    # { line id => text } for the purchase's items' price boxes on Edit
    # order; Orders::UpdatePurchase reads the text and refuses what isn't a
    # price.
    def edited_prices
      params.fetch(:prices, {}).permit(@purchase.order_lines.map(&:id)).to_h.transform_values(&:to_s)
    end

    # The ledger to record the purchase in, when Record in ledger is ticked
    # (spec §6). Checked before anything is recorded, so a ledger the buyer
    # can't add to refuses the purchase too.
    def ledger_choice
      return unless params[:record_in_ledger] == "1" && Orders::LedgerRecording.ledger_on?

      ledger = Ledger.find_by(id: params[:ledger_id])
      Orders::RecordInLedger.check!(ledger: ledger, by: current_user.person)
      ledger
    end

    # An active payment method, or the purchase's own one even if it has
    # since been retired.
    def payment_method_choice(id)
      return nil if id.blank?

      PaymentMethod.active.find_by(id: id) || (PaymentMethod.find_by(id: id) if @purchase&.payment_method_id == id)
    end

    def recorded_notice(purchase)
      waiting = purchase.order_lines.reload.count(&:needs_reapproval?)
      return "Purchase recorded." if waiting.zero?

      "Purchase recorded. #{waiting} #{waiting == 1 ? 'item costs' : 'items cost'} more than was approved, " \
        "so #{waiting == 1 ? 'it needs' : 'they need'} re-approval."
    end
  end
end
