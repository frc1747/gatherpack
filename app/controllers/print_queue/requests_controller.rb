module PrintQueue
  # Asking for 3D prints: the list, the form with its draft that saves
  # itself, the request's page, and what people do from there. Taking and
  # moving prints on is PrintsController's.
  class RequestsController < BaseController
    include ListsState

    # The list's choices, as ?show=.
    SHOWS = { "mine" => "My requests", "open" => "Open", "done" => "Done", "all" => "All" }.freeze

    before_action :set_print_request, except: %i[index new create]
    helper_method :form_parts

    # GET /print_queue/requests
    def index
      authorize PrintRequest
      requests = policy_scope(PrintRequest)
      mine = requests.where(requested_by: current_person)
        .or(requests.where(id: PrintRequestFollower.where(person: current_person).select(:print_request_id)))
      @show = SHOWS.key?(params[:show]) ? params[:show] : (mine.exists? ? "mine" : "open")
      requests = case @show
      when "mine" then mine
      when "open" then requests.where(status: %i[open changes_requested])
      when "done" then requests.done
      else requests
      end
      @q = requests.ransack(search_for(params[:search]).merge(s: params.dig(:q, :s)))
      @print_requests = @q.result.includes(:requested_by,
        print_parts: [ :print_material, :print_color, :print_strength, { print_jobs: :person }, { print_files: { file_attachment: :blob } } ])
      # After a chosen sort too, so requests that tie keep their page.
      @print_requests = @show == "open" ? @print_requests.in_queue_order : @print_requests.order(number: :desc)
      @print_requests = @print_requests.page(params[:page])
      @list_state = list_state("requests")
    end

    # GET /print_queue/requests/new
    def new
      @print_request = authorize PrintRequest.new(requested_by: current_person)
    end

    # POST /print_queue/requests
    # Starts the draft. The form's script sends JSON, the first time
    # something is typed or a file is dropped.
    def create
      @print_request = authorize PrintRequest.new(requested_by: current_person)
      save_form(:new)
    end

    # GET /print_queue/requests/1
    # step: ask_for_changes or decline shows that form at the top.
    def show
      @step = params[:step] if params[:step].in?(%w[ask_for_changes decline]) && policy(@print_request).public_send(:"#{params[:step]}?")
    end

    # GET /print_queue/requests/1/edit
    def edit
    end

    # PATCH /print_queue/requests/1
    def update
      save_form(:edit)
    end

    # DELETE /print_queue/requests/1
    # Only a draft; anything else is cancelled.
    def destroy
      PrintQueue::Actions.discard_draft(@print_request, by: current_person)
      redirect_to print_queue_requests_path, notice: "Draft deleted", status: :see_other
    end

    # POST /print_queue/requests/1/submit
    def submit
      PrintQueue::Actions.submit(@print_request, by: current_person)
      back_to_request "Request sent"
    end

    # POST /print_queue/requests/1/resubmit
    def resubmit
      PrintQueue::Actions.resubmit(@print_request, by: current_person, comment: params[:comment])
      back_to_request "Request sent again"
    end

    # POST /print_queue/requests/1/cancel
    def cancel
      PrintQueue::Actions.cancel(@print_request, by: current_person, comment: params[:comment])
      back_to_request "Request cancelled"
    end

    # POST /print_queue/requests/1/decline
    def decline
      PrintQueue::Actions.decline(@print_request, by: current_person, comment: params[:comment])
      back_to_request "Request declined"
    end

    # POST /print_queue/requests/1/ask_for_changes
    def ask_for_changes
      PrintQueue::Actions.ask_for_changes(@print_request, by: current_person, comment: params[:comment])
      back_to_request "Sent back for changes"
    end

    # POST /print_queue/requests/1/comment
    def comment
      PrintQueue::Actions.comment(@print_request, by: current_person, comment: params[:comment])
      redirect_to print_queue_request_path(@print_request, anchor: "timeline"), status: :see_other
    end

    # POST /print_queue/requests/1/follow
    def follow
      PrintQueue::Actions.follow(@print_request, by: current_person)
      back_to_request "You're following this request"
    end

    # DELETE /print_queue/requests/1/follow
    def unfollow
      PrintQueue::Actions.unfollow(@print_request, by: current_person)
      back_to_request "You've stopped following this request"
    end

    # POST /print_queue/requests/1/do_first
    # on=0 puts it back in its place. back= returns to a list (ListsState).
    def do_first
      PrintQueue::Actions.set_do_first(@print_request, by: current_person, on: on?)
      back_from_flag(on? ? "This request is at the top of the queue" : "This request is back in its place in the queue")
    end

    # POST /print_queue/requests/1/keep_files
    # on=0 lets them be cleared again. back= as above.
    def keep_files
      PrintQueue::Actions.keep_files(@print_request, by: current_person, on: on?)
      back_from_flag(on? ? "These files will be kept" : "These files will be cleared with other old ones")
    end

    # POST /print_queue/requests/1/duplicate
    def duplicate
      draft = PrintQueue::Actions.duplicate(@print_request, by: current_person)
      without = draft.print_parts.reject(&:design?).map(&:name)
      flash[:alert] = "The files for #{without.to_sentence} weren't kept. Upload them again." if without.any?
      redirect_to edit_print_queue_request_path(draft), notice: "Duplicated. Check it, then send it.", status: :see_other
    end

    # GET /print_queue/requests/1/download_all
    # The current version of each part's file and its extras, as one zip.
    def download_all
      files = stored_files
      raise PrintQueue::Refused, "None of this request's files are kept here." if files.empty?
      if files.sum(&:byte_size) > PrintQueue::ZipStream::MAX_BYTES
        raise PrintQueue::Refused, "These files are too big to download together. Download them one at a time."
      end

      name = [ @print_request.number, @print_request.display_title.parameterize.first(80).presence ].compact.join("-")
      response.headers["Content-Type"] = "application/zip"
      response.headers["X-Content-Type-Options"] = "nosniff"
      response.headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(disposition: "attachment", filename: "#{name}.zip")
      response.headers["Cache-Control"] = "private, no-store"
      # Zipped as it's sent, so nothing is held in memory.
      self.response_body = PrintQueue::ZipStream.new(unique_names(files))
    end

    private

    # Each action's permission is the policy question of the same name.
    def set_print_request
      @print_request = policy_scope(PrintRequest)
        .includes(:requested_by, print_request_followers: :person,
          print_parts: [ :print_material, :print_color, :print_strength, { print_files: { file_attachment: :blob } },
            { print_jobs: %i[person printer pickup_place print_file print_material print_color] } ])
        .find(params[:id])
      authorize @print_request
    end

    def back_to_request(notice)
      redirect_to print_queue_request_path(@print_request), notice: notice, status: :see_other
    end

    # To the list it was changed in, else the request's page. A list that
    # comes back alone has nowhere to show the notice.
    def back_from_flag(notice)
      list = list_to_return_to
      return back_to_request(notice) if list.nil?

      redirect_to list, notice: (notice unless turbo_frame_request?), status: :see_other
    end

    # Someone else may have finished the request since the list was drawn.
    def pundit_not_authorized
      list = list_to_return_to if turbo_frame_request?
      list ? redirect_to(list, alert: "You are not allowed to do that", status: :see_other) : super
    end

    def on?
      params[:on] != "0"
    end

    # By number ("#142"), or by name, part, what it's for or who asked.
    # Digits alone are either: "608" is a request, or a 608 bearing holder.
    def search_for(text)
      text = text.to_s.strip
      number = text[/\A#?(\d{1,9})\z/, 1]
      return { number_eq: number } if number && text.start_with?("#")

      { m: "or", title_or_purpose_or_part_name_or_requested_by_name_i_cont: text, number_eq: number }
    end

    # -- The form --------------------------------------------------------------

    def form_parts
      @form ? @form.parts : @print_request.print_parts
    end

    def save_form(template)
      @form = PrintQueue::RequestForm.new(@print_request, by: current_person, params: form_params)
      saved = @form.save
      @print_request = @form.print_request
      return not_saved(@form.errors, template) unless saved

      remove_what_was_asked
      respond_to do |format|
        format.json do
          render json: { update_url: print_queue_request_path(@print_request), edit_url: edit_print_queue_request_path(@print_request),
            files_url: print_queue_request_files_path(@print_request), parts_url: print_queue_request_parts_path(@print_request) }
        end
        format.html { params[:send_request].present? ? send_request : stay_or_leave }
      end
    end

    def not_saved(errors, template)
      respond_to do |format|
        format.json { render json: { errors: errors }, status: :unprocessable_entity }
        format.html do
          flash.now[:alert] = errors.to_sentence
          render (@print_request.persisted? ? :edit : template), status: :unprocessable_entity
        end
      end
    end

    # The form's Remove buttons, when there's no script to send them alone.
    # Each is asked about first (ask_remove_part, ask_remove_file).
    def remove_what_was_asked
      if params[:remove_part].present?
        PrintQueue::Actions.remove_part(@print_request.print_parts.find(params[:remove_part]), by: current_person)
      elsif params[:remove_file].present?
        PrintQueue::Actions.remove_file(PrintFile.where(print_part: @print_request.print_parts).find(params[:remove_file]), by: current_person)
      end
    end

    def send_request
      # Asking for fewer can leave nothing to do.
      return back_to_request("Saved") if @print_request.finished?

      if @print_request.changes_requested?
        PrintQueue::Actions.resubmit(@print_request, by: current_person)
        back_to_request "Request sent again"
      else
        PrintQueue::Actions.submit(@print_request, by: current_person)
        back_to_request "Request sent"
      end
    rescue PrintQueue::Refused => e
      @form = nil
      @print_request = PrintRequest.find(@print_request.id)
      not_saved([ e.message ], :edit)
    end

    def stay_or_leave
      asking = params.permit(:ask_remove_part, :ask_remove_file).to_h.compact_blank
      stay = @print_request.draft? || asking.any? || params.values_at(:remove_part, :remove_file, :add_link).any?(&:present?)
      redirect_to (stay ? edit_print_queue_request_path(@print_request, asking) : print_queue_request_path(@print_request)),
        notice: "Saved", status: :see_other
    end

    def form_params
      form = params.fetch(:print_request, {})
      parts = form[:parts].respond_to?(:keys) ? form[:parts] : {}
      ids = parts.keys.select { |id| parts[id].respond_to?(:permit) }
      form.permit(:title, :purpose, :needed_by, :asap, files: [], link: %i[url name]).to_h.merge(
        parts: ids.to_h { |id| [ id, parts[id].permit(*PrintPart::EDITABLE_FIELDS, :file, extras: []).to_h ] }
      )
    end

    # -- Download all ----------------------------------------------------------

    def stored_files
      files = @print_request.print_parts.flat_map { |part| [ part.current_file, *part.extra_files ] }.compact
      files.select { |file| file.stored? && file.file.blob.service.exist?(file.file.blob.key) }
    end

    # [name, blob] pairs, named as single downloads are, with a number added
    # to a name already used.
    def unique_names(files)
      used = Set.new
      files.map do |file|
        extension = File.extname(file.download_name)
        base = file.download_name.delete_suffix(extension)
        name = file.download_name
        count = 1
        name = "#{base}-#{count += 1}#{extension}" until used.add?(name.downcase)
        [ name, file.file.blob ]
      end
    end
  end
end
