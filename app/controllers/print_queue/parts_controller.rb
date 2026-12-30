module PrintQueue
  # The parts of a request, one at a time. The request form saves them all
  # together (RequestsController#update).
  class PartsController < BaseController
    include PartAnswers

    before_action :set_print_request
    before_action :set_part, only: %i[size update destroy]

    # POST /print_queue/requests/1/parts
    # A part whose design is kept online: its link and name.
    def create
      authorize @print_request, :update?
      part = PrintQueue::Actions.add_part(@print_request, part_params, by: current_person)
      answer_with_part(part, notice: "#{part.name} added")
    end

    # PATCH /print_queue/requests/1/parts/1
    def update
      PrintQueue::Actions.edit_part(@part, part_params, by: current_person)
      answer_with_part(@part, notice: "Saved")
    end

    # DELETE /print_queue/requests/1/parts/1
    def destroy
      PrintQueue::Actions.remove_part(@part, by: current_person)
      respond_to do |format|
        format.json { render json: { id: @part.id } }
        format.html { redirect_to_request(@print_request, notice: "#{@part.name} removed") }
      end
    end

    # GET /print_queue/requests/1/parts/1/size
    # The part's size, for a page that was shown before it was read. form=1
    # is the request form's, with the units chosen there, saved or not.
    def size
      @part.units = params[:units].presence_in(PrintPart::UNITS.keys) if params[:form]
      render partial: "print_queue/parts/size", locals: { part: @part, form: params[:form].present? }
    end

    private

    def set_part
      @part = authorize policy_scope(PrintPart).where(print_request_id: @print_request.id).find(params[:id])
    end

    def part_params
      params.fetch(:part, {}).permit(*PrintPart::EDITABLE_FIELDS)
    end
  end
end
