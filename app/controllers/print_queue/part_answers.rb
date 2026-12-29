module PrintQueue
  # How the parts and files actions answer: the part's fields as they are
  # now, for the request form's script, or back to the page they came from.
  module PartAnswers
    private

    def set_print_request
      @print_request = policy_scope(PrintRequest).find(params[:request_id])
    end

    def answer_with_part(part, notice:)
      respond_to do |format|
        format.json do
          part = PrintPart.find(part.id)
          render json: { id: part.id, html: render_to_string(partial: "print_queue/parts/fields", formats: [ :html ], locals: { part: part }) }
        end
        format.html { redirect_to_request(part.print_request, notice: notice) }
      end
    end

    def redirect_to_request(print_request, notice:)
      page = print_request.draft? ? edit_print_queue_request_path(print_request) : print_queue_request_path(print_request)
      redirect_to page, notice: notice, status: :see_other
    end
  end
end
