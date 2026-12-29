module PrintQueue
  # What the request page needs of prints: taking some, saying they arrived,
  # and reporting a problem.
  class PrintsController < BaseController
    # POST /print_queue/prints
    def create
      print_request = policy_scope(PrintRequest).find(params[:request_id])
      authorize print_request, :take?
      parts = params[:parts].respond_to?(:to_unsafe_h) ? params[:parts].to_unsafe_h : nil
      PrintQueue::Actions.take(print_request, by: current_person, expected_on: params[:expected_on], parts: parts)
      back_to print_request, "Taken"
    end

    # POST /print_queue/prints/collect
    def collect
      prints = policy_scope(PrintJob).where(id: params[:ids] || params[:id]).to_a
      raise Pundit::NotAuthorizedError if prints.empty?

      prints.each { |print| authorize print.print_request, :receive? }
      PrintQueue::Actions.collect(prints, by: current_person)
      back_to prints.first.print_request, "Marked as picked up"
    end

    # POST /print_queue/prints/1/problem
    def problem
      print = policy_scope(PrintJob).find(params[:id])
      authorize print.print_request, :receive?
      PrintQueue::Actions.problem(print, by: current_person, quantity: params[:quantity], comment: params[:comment], fix: params[:fix])
      back_to print.print_request, "Problem reported"
    end

    private

    def back_to(print_request, notice)
      redirect_back fallback_location: print_queue_request_path(print_request), notice: notice, status: :see_other
    end
  end
end
