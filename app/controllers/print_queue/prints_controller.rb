module PrintQueue
  # To print (the print team's one screen), taking parts, and every step a
  # print goes through. A step takes one print (:id) or several (ids[]), and
  # moves all of them or none.
  class PrintsController < BaseController
    include PrintDetails
    include ListsState

    # What a step does, for "2 × Bracket can't be started".
    STEP_WORDS = {
      start?: "started", printed?: "marked as printed", drop_off?: "dropped off", expected?: "given a new date",
      give_back?: "put back in the queue", collect?: "picked up", problem?: "sent back"
    }.freeze

    before_action :set_prints, except: %i[index create]

    # GET /print_queue/prints
    # material_id= limits what's waiting to requests with something to take
    # in that material, or "none" for parts that don't say. fits=1 limits it
    # to those with something to take that fits one of the person's printers.
    def index
      authorize PrintJob
      access = PrintQueue::Access.for(current_person)
      @takes = access.prints?
      @manages = access.manages?
      @mine = with_details(PrintQueue::WaitingOn.for(current_person).mine_to_print)
      @others = @manages ? with_details(prints_of_others.to_a) : []
      @waiting = @takes || @manages ? requests_to_take : []
      @list_state = list_state("to_print")
      # Someone who only has prints of their own left asks for nothing else.
      skip_policy_scope
    end

    # POST /print_queue/prints
    # parts[id] = how many to take of each; without it, everything left.
    def create
      authorize PrintJob
      print_request = policy_scope(PrintRequest).find(params[:print_request_id])
      prints = PrintQueue::Actions.take(print_request, by: current_person, expected_on: params[:expected_on],
        parts: params.permit(parts: {})[:parts].to_h.presence, printer: chosen_printer)
      done "You took #{names(prints)}."
    end

    # POST /print_queue/prints/1/start
    # What it's printed with; grams are for one. For several, what's left
    # blank is as each request asks.
    def start
      details = @prints.one? ? filament.merge(grams: params[:grams]) : filament
      each_print(:start?) { |print| PrintQueue::Actions.start(print, by: current_person, **details) }
      done "Started #{names(@prints)}."
    end

    # POST /print_queue/prints/1/printed
    # Several at once all came out; good and rest are for one, and the
    # filament for one that was never started.
    def printed
      details = @prints.one? ? { good: params[:good], rest: params[:rest], **filament } : {}
      # Without its box, the grams planned at Start count.
      details[:grams] = params[:grams] if @prints.one? && params.key?(:grams)
      each_print(:printed?) { |print| PrintQueue::Actions.printed(print, by: current_person, **details) }
      done printed_notice
    end

    # POST /print_queue/prints/1/drop_off
    def drop_off
      check(:drop_off?)
      place = PrintPickupPlace.active.find_by(id: params[:pickup_place_id])
      PrintQueue::Actions.drop_off(@prints, by: current_person, place: place)
      done "Dropped off #{names(@prints)}: #{place.name}."
    end

    # POST /print_queue/prints/1/give_back
    def give_back
      each_print(:give_back?) { |print| PrintQueue::Actions.give_back(print, by: current_person, comment: params[:comment]) }
      done "#{names(@prints)} went back in the queue."
    end

    # POST /print_queue/prints/1/expected
    def expected
      each_print(:expected?) { |print| PrintQueue::Actions.change_expected(print, by: current_person, on: params[:expected_on]) }
      done "New date saved."
    end

    # POST /print_queue/prints/collect
    def collect
      check(:collect?)
      PrintQueue::Actions.collect(@prints, by: current_person)
      done "Picked up #{names(@prints)}.", fallback: request_path
    end

    # POST /print_queue/prints/1/problem
    def problem
      each_print(:problem?) do |print|
        PrintQueue::Actions.problem(print, by: current_person, comment: params[:comment], quantity: params[:quantity], fix: params[:fix].presence || :again)
      end
      done problem_notice, fallback: request_path
    end

    private

    # In the order of their requests' locks, so two people moving several
    # prints at once can't each wait for the other.
    def set_prints
      ids = params[:id] ? [ params[:id] ] : Array(params[:ids]).map(&:to_s).uniq
      raise PrintQueue::Refused, "Tick at least one print." if ids.empty?

      @prints = ids.map { |id| policy_scope(PrintJob).includes(print_part: :print_request).find(id) }
        .sort_by { |print| [ print.print_part.print_request_id, print.id ] }
      @prints.each { |print| authorize print, :show? }
    end

    # Names the prints that can't make this step, when several were ticked.
    # The actions check each one again, and say what's wrong with a single one.
    def check(step)
      return if @prints.one?

      stuck = @prints.reject { |print| policy(print).public_send(step) }
      return if stuck.empty?

      raise PrintQueue::Refused, "Nothing was changed. #{names(stuck)} can't be #{STEP_WORDS.fetch(step)} now."
    end

    def each_print(step, &block)
      check(step)
      PrintJob.transaction { @prints.each(&block) }
    end

    # The steps on To print can be the last thing someone who has left the
    # print team may do there, so going back would only turn them away.
    def done(notice, fallback: print_queue_prints_path)
      PrintQueue::Current.reset
      if fallback == print_queue_prints_path && !PrintJobPolicy.new(current_user, PrintJob).index?
        redirect_to PrintRequestPolicy.new(current_user, PrintRequest).index? ? print_queue_requests_path : root_path, notice: notice
      else
        redirect_back fallback_location: fallback, notice: notice
      end
    end

    # To print can be the page someone came from after they may no longer
    # open it, so being turned away from it never goes back.
    def pundit_not_authorized
      return super if prefetch? || action_name != "index"

      flash.keep
      redirect_to root_path, notice: flash[:notice] || "You are not allowed to do that"
    end

    def request_path
      print_queue_request_path(@prints.first.print_part.print_request)
    end

    def names(prints)
      prints.map(&:identifier_name).to_sentence
    end

    def printed_notice
      good = @prints.select(&:printed?)
      return "Marked #{names(good)} as printed." if good.any?

      @prints.first.taken? ? "It's still yours to print again." : "#{names(@prints)} went back in the queue."
    end

    # A part whose file was cleared waits for a new one, whichever fix was
    # chosen.
    def problem_notice
      return "Problem reported. Upload the fixed file when it's ready." if params[:fix] == "design"
      return "Problem reported. Upload a file for it, so it can be printed again." if @prints.any? { |print| print.print_part.reload.waiting_for_file? }

      "Problem reported. It's back in the queue."
    end

    def filament
      { material: params[:print_material_id], color: params[:print_color_id], filament_owner: params[:filament_owner] }
    end

    def chosen_printer
      return if params[:printer_id].blank?

      policy_scope(Printer).find_by(id: params[:printer_id]) || raise(PrintQueue::Refused, "Choose one of your own printers, or one of the group's.")
    end

    def prints_of_others
      policy_scope(PrintJob).in_hand.where.not(person_id: current_person.id)
        .order(Arel.sql("expected_on ASC NULLS LAST"), :taken_at, :id)
    end

    def requests_to_take
      requests = policy_scope(PrintRequest).merge(PrintRequest.to_take)
        .includes(:requested_by, print_parts: [ :print_material, :print_color, :print_strength, { print_jobs: :person }, { print_files: { file_attachment: :blob } } ]).to_a
      parts = requests.to_h { |print_request| [ print_request, print_request.print_parts.select { |part| part.to_take.positive? } ] }
      @materials = parts.values.flatten.filter_map(&:print_material).uniq.sort_by { |material| [ material.position, material.name ] }
      @no_material = parts.values.flatten.any? { |part| part.print_material.nil? }
      @material_id = params[:material_id].presence_in([ *@materials.map(&:id), ("none" if @no_material) ])
      @my_printers = Printer.active.where(owner_id: current_person.id).select(&:bed_size)
      @fits = @my_printers.any? && params[:fits] == "1"
      requests.select { |print_request| parts[print_request].any? { |part| wanted_material?(part) && (!@fits || fits_mine?(part)) } }
    end

    def wanted_material?(part)
      @material_id.nil? || (part.print_material_id || "none") == @material_id
    end

    # Not when its size isn't known.
    def fits_mine?(part)
      size = part.current_file&.outer_size
      @my_printers.any? { |printer| printer.fits?(size) }
    end
  end
end
