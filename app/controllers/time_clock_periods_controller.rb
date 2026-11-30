class TimeClockPeriodsController < InternalController
  before_action :set_time_clock_period, only: %i[ show summary edit update destroy ]
  before_action :permission_keys, only: %i[ new create edit update ]

  # The longest span the summary lays out day by day.
  MAX_SUMMARY_SPAN = 400.days

  # GET /time_clock_periods
  def index
    @q = policy_scope(TimeClockPeriod).ransack(params[:q])
    @q.sorts = "start_time desc" if @q.sorts.empty?
    @time_clock_periods = @q.result(distinct: true).order(start_time: :desc, end_time: :desc, name: :asc).page(params[:page])
  end

  # GET /time_clock_periods/1
  def show
    @q = policy_scope(TimeClockPunch).where(time_clock_period: @time_clock_period).ransack(params[:q], auth_object: current_user)
    @time_clock_punches = @q.result(distinct: true).includes(:person).order(start_time: :desc, end_time: :desc).page(params[:page])
    @time_clock_punches.each do |punch|
      if policy(punch).edit?
        @has_editable_punches = true
        break
      end
    end
    @has_editable_punches ||= false
  end

  def summary
    time_zone = Settings[:time_zone].presence || "UTC"

    @punches = policy_scope(TimeClockPunch)
      .where(time_clock_period: @time_clock_period)
      .where.not(end_time: nil)

    # A time that doesn't read, or a span longer than MAX_SUMMARY_SPAN, falls
    # back to the period's own dates.
    period_start = @time_clock_period.start_time.in_time_zone(time_zone)
    period_end   = @time_clock_period.end_time.in_time_zone(time_zone)
    starts_at = summary_time(params[:starts_at])
    ends_at   = summary_time(params[:ends_at])
    starts_at = ends_at = nil if (ends_at || period_end) - (starts_at || period_start) > MAX_SUMMARY_SPAN
    @punches = @punches.where("start_time >= ?", starts_at) if starts_at
    @punches = @punches.where("start_time <= ?", ends_at) if ends_at

    @start_date = (starts_at || period_start).to_date
    @end_date   = (ends_at || period_end).to_date

    @daily_stats = (@start_date..@end_date).each_with_object({}) do |date, h|
      h[date] = { hours: 0.0, people: Set.new }
    end

    @punches.each do |punch|
      day = punch.start_time.in_time_zone(time_zone).to_date
      @daily_stats[day] ||= { hours: 0.0, people: Set.new }
      @daily_stats[day][:hours] += punch.hours
      @daily_stats[day][:people] << punch.person_id
    end

    @daily_stats.transform_values! { |v| { hours: v[:hours].round(2), people: v[:people].size } }

    @total_hours  = @daily_stats.sum { |_, v| v[:hours] }.round(2)
    @people = @punches.includes(:person).map(&:person).uniq
    @total_people = @people.size

    @calendar_events = @daily_stats.filter_map do |date, stats|
      next if stats[:hours].zero?
      {
        title: "#{stats[:hours]} hrs · #{stats[:people]} #{"person".pluralize(stats[:people])}",
        start: date.iso8601,
        allDay: true,
        backgroundColor: "#0d6efd",
        borderColor: "#0a58ca",
        textColor: "#ffffff",
        extendedProps: { icon: "fa-clock" }
      }
    end
  end

  # GET /time_clock_periods/new
  def new
    @time_clock_period = authorize TimeClockPeriod.new
  end

  # GET /time_clock_periods/1/edit
  def edit
  end

  # POST /time_clock_periods
  def create
    @time_clock_period = authorize TimeClockPeriod.new(time_clock_period_params)

    if @time_clock_period.save
      redirect_to @time_clock_period, notice: "Time clock period was successfully created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  # PATCH/PUT /time_clock_periods/1
  def update
    # set_time_clock_period checked it as stored; check it as it will be saved too, so
    # it can't be moved somewhere the user doesn't manage.
    @time_clock_period.assign_attributes(time_clock_period_params)
    authorize @time_clock_period

    if @time_clock_period.save
      redirect_to @time_clock_period, notice: "Time clock period was successfully updated.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  # DELETE /time_clock_periods/1
  def destroy
    @time_clock_period.destroy!
    redirect_to time_clock_periods_url, notice: "Time clock period was successfully destroyed.", status: :see_other
  end

  private
    # Use callbacks to share common setup or constraints between actions.
    def set_time_clock_period
      @time_clock_period = authorize policy_scope(TimeClockPeriod).find(params[:id])
    end

    def permission_keys
      @permissions_keys = TimeClockPeriod.permissions.keys.reject { |key| key == "added_by_admin" unless current_user.admin }.reject { |key| key == "added_by_manager" unless current_user.person.manager? }
    end

    # Only allow a list of trusted parameters through.
    def time_clock_period_params
      params.require(:time_clock_period).permit(:name, :start_time, :end_time, :permission, :team_id)
    end

    # The summary's filter sends ISO 8601 times (datetime-local fields);
    # anything else (junk, out of range, a year the database can't compare)
    # is nil.
    def summary_time(value)
      time = Time.zone.iso8601(value) if value.is_a?(String) && value.present?
      time if time&.year&.between?(1900, 2200)
    rescue ArgumentError
      nil
    end
end
