module PrintQueue
  # A part's files. Downloads come through here, never by an Active Storage
  # link, so every one checks that the person may see the request.
  class FilesController < BaseController
    include PartAnswers

    before_action :set_print_request, only: %i[create replace]

    # GET /print_queue/files/1
    # Always an attachment of plain bytes, whatever the file is, so the
    # browser never opens one.
    def show
      file = authorize policy_scope(PrintFile).includes(print_part: %i[print_request print_material]).find(params[:id])
      blob = file.file.blob
      raise PrintQueue::Refused, "#{file.filename} isn't kept here any more." unless blob&.service&.exist?(blob.key)

      response.headers["Content-Type"] = PrintFile::CONTENT_TYPE
      response.headers["X-Content-Type-Options"] = "nosniff"
      response.headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(disposition: "attachment", filename: file.download_name)
      response.headers["Content-Length"] = blob.byte_size.to_s
      response.headers["Cache-Control"] = "private, no-store"
      # Sent a piece at a time, so a large file is never held in memory.
      self.response_body = Enumerator.new { |body| blob.download { |piece| body << piece } }
    end

    # POST /print_queue/requests/1/files
    # POST /print_queue/requests/1/parts/1/files
    # A file for the request becomes a part, named after it; one for a part
    # is its model when it has none, or an extra.
    def create
      if params[:part_id]
        PrintQueue::Actions.add_file(part = set_part, params[:file], by: current_person)
      else
        authorize @print_request, :update?
        part = PrintQueue::Actions.add_part(@print_request, {}, by: current_person, upload: params[:file].presence || refuse_blank)
      end
      answer_with_part(part, notice: "File added")
    end

    # POST /print_queue/requests/1/parts/1/files/replace
    # reprint: { part id => "1" } prints again those made from an older one.
    def replace
      part = set_part
      file = PrintQueue::Actions.replace_file(part, params[:file], by: current_person, reprint: reprint?(part))
      answer_with_part(part, notice: "Version #{file.version} added")
    end

    # DELETE /print_queue/files/1
    def destroy
      file = authorize policy_scope(PrintFile).find(params[:id])
      PrintQueue::Actions.remove_file(file, by: current_person)
      answer_with_part(file.print_part, notice: "#{file.filename} removed")
    end

    private

    def set_part
      authorize policy_scope(PrintPart).where(print_request_id: @print_request.id).find(params[:part_id]), :update?
    end

    def refuse_blank
      raise PrintQueue::Refused, "Choose a file."
    end

    def reprint?(part)
      params[:reprint].respond_to?(:key?) && params[:reprint][part.id] == "1"
    end
  end
end
