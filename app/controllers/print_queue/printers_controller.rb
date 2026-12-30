module PrintQueue
  # The print team's printers. Everyone on it adds and looks after their
  # own; managers look after the group's and everyone's.
  class PrintersController < BaseController
    include PrintDetails

    FIELDS = %i[name model bed_x bed_y bed_z note taking_prints active].freeze

    before_action :set_printer, only: %i[show edit update destroy]

    # GET /print_queue/printers
    # status=retired lists the ones no longer in use.
    def index
      authorize Printer
      printers = policy_scope(Printer)
      @retired = params[:status] == "retired"
      @active_count = printers.active.count
      @retired_count = printers.where(active: false).count
      @printers = printers.where(active: !@retired).includes(:owner, :print_materials, printer_nozzles: :print_nozzle_type)
        .sort_by { |printer| [ printer.group_owned? ? 0 : 1, printer.name.downcase ] }
      @current = policy_scope(PrintJob).printing.where(printer_id: @printers.map(&:id)).includes(:person, :print_part).order(:started_at).group_by(&:printer_id)
    end

    # GET /print_queue/printers/1
    def show
      prints = policy_scope(PrintJob).where(printer: @printer)
      @current = with_details(prints.printing.order(:started_at))
      @printed = prints.includes(:person, print_part: { print_request: :print_parts }).where.not(printed_at: nil).order(printed_at: :desc).page(params[:page])
    end

    # GET /print_queue/printers/new
    def new
      @printer = Printer.new
      @printer.owner = current_person unless policy(@printer).set_owner?
      authorize @printer
      @material_ids = []
      @nozzles = PrintQueue::NozzleRows.new(@printer)
    end

    # POST /print_queue/printers
    def create
      @printer = Printer.new
      assign
      authorize @printer
      if save
        redirect_to print_queue_printer_path(@printer), notice: "#{@printer.name} was added."
      else
        render :new, status: :unprocessable_content
      end
    end

    # GET /print_queue/printers/1/edit
    def edit
      @material_ids = @printer.print_material_ids
      @nozzles = PrintQueue::NozzleRows.new(@printer)
    end

    # PATCH/PUT /print_queue/printers/1
    def update
      assign
      authorize @printer
      if save
        redirect_to print_queue_printer_path(@printer), notice: "#{@printer.name} was saved.", status: :see_other
      else
        render :edit, status: :unprocessable_content
      end
    end

    # DELETE /print_queue/printers/1
    # One with prints on record can only be retired.
    def destroy
      if @printer.destroy
        redirect_to print_queue_printers_path, notice: "#{@printer.name} was deleted.", status: :see_other
      else
        redirect_to print_queue_printer_path(@printer), alert: "#{@printer.name} has prints on record. Retire it instead.", status: :see_other
      end
    end

    private

    def set_printer
      @printer = authorize policy_scope(Printer).find(params[:id])
    end

    def assign
      @printer.assign_attributes(params.fetch(:printer, {}).permit(*FIELDS))
      if policy(@printer).set_owner?
        @printer.owner = chosen_owner if params[:printer]&.key?(:owner_id)
      elsif @printer.new_record?
        @printer.owner = current_person
      end
      posted = params.dig(:printer, :print_material_ids)
      @material_ids = posted ? PrintMaterial.where(id: posted).ids : @printer.print_material_ids
      @nozzles = PrintQueue::NozzleRows.new(@printer, nozzle_params)
    end

    # Nil when the rows weren't on the form that was sent.
    def nozzle_params
      return unless params[:printer]&.key?(:default_nozzle)

      rows = params[:printer][:nozzles]
      keys = rows.respond_to?(:keys) ? rows.keys.select { |key| rows[key].respond_to?(:permit) } : []
      { default_nozzle: params[:printer][:default_nozzle].to_s, nozzles: keys.to_h { |key| [ key, rows[key].permit(:size, :print_nozzle_type_id, :remove).to_h ] } }
    end

    # Someone on the print team, whoever has it now, or nobody (the group's).
    def chosen_owner
      id = params[:printer][:owner_id].presence
      return if id.nil?
      return @printer.owner if id == @printer.owner_id

      helpers.printer_owner_choices(@printer).find { |person| person.id == id } || raise(PrintQueue::Refused, "Choose someone on the print team.")
    end

    # The printer with its materials and nozzles, or none of it. Materials
    # and nozzles are added and removed one at a time so each is on record.
    def save
      Printer.transaction do
        # Both are checked, so every mistake shows at once.
        nozzles_valid = @nozzles.valid?
        next false unless @printer.valid? && nozzles_valid && @printer.save

        @nozzles.save!

        @printer.printer_materials.where.not(print_material_id: @material_ids).destroy_all
        (@material_ids - @printer.printer_materials.pluck(:print_material_id)).each do |id|
          @printer.printer_materials.create!(print_material_id: id)
        end
        true
      end
    end
  end
end
