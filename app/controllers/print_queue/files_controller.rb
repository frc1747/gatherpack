module PrintQueue
  # A part's files. Downloads come through here, never by an Active Storage
  # link, so every one checks that the person may see the request.
  class FilesController < BaseController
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
  end
end
