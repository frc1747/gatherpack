module Orders
  class ApprovalsController < BaseController
    # GET /orders/approvals
    # To approve: the requests waiting on a step the viewer can decide, and
    # those with items needing re-approval, the most urgent first, from
    # Orders::WaitingOn.
    def index
      authorize OrderApproval
      rows = Orders::WaitingOn.for(current_user.person).to_decide
      visible = policy_scope(OrderRequest).where(id: rows.map(&:id)).ids.to_set
      @order_requests = rows.select { |order_request| visible.include?(order_request.id) }
      ActiveRecord::Associations::Preloader.new(records: @order_requests, associations: [ :requested_by, { order_lines: :vendor } ]).call
    end
  end
end
