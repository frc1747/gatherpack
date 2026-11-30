class CalendarController < InternalController
  def index
    # The page itself lists nothing; it loads its entries from #calendar.
    skip_policy_scope
  end

  def calendar
    # Every list below goes through policy_scope; there is no one record to
    # authorize.
    skip_authorization
    respond_to do |format|
      format.html { redirect_to calendar_index_path }
      format.json do
        start_time = calendar_time(params[:start_time])
        end_time = calendar_time(params[:end_time])
        query = params[:q].is_a?(ActionController::Parameters) ? params[:q] : {}
        next render(json: [], status: :bad_request) unless start_time && end_time &&
          single_value?(params[:person_id]) && single_value?(query[:team_id_eq])

        if params[:events]
          ransacked_events = policy_scope(Event).ransack(params[:q]).result(distinct: true)
          ransacked_events = ransacked_events.joins(:checkins).where(checkins: { person_id: params[:person_id] }) if params[:person_id]
          @events = ransacked_events.where("start_time >= ? AND start_time <= ?", start_time, end_time)
            .or(ransacked_events.where("start_time <= ? AND end_time >= ?", start_time, start_time))
        end

        if params[:birthdays]
          @start_time_doy = start_time.to_date.yday
          @end_time_doy = end_time.to_date.yday
          @start_time_year = start_time.year
          @end_time_year = end_time.year

          ransacked_people = policy_scope(Person).ransack(
            { display_name_i_cont: query[:name_i_cont] },
            auth_object: current_user
          ).result(distinct: true)
          ransacked_people = ransacked_people.where(id: Team.find(query[:team_id_eq]).all_people.select(:id)) if query[:team_id_eq].present?
          ransacked_people = ransacked_people.where(id: params[:person_id]) if params[:person_id]
          birthday_field = PersonField.system.find_by(system_source: "birthday")
          ransacked_people = ransacked_people.where(id: birthday_field.readable_subjects_for(current_user.person).select(:id)) if birthday_field
          @birthdays = ransacked_people.where("DATE_PART('doy', birthday) >= ? AND DATE_PART('doy', birthday) <= ? AND DATE_PART('year', birthday) <= ?", @start_time_doy >= @end_time_doy ? 0 : @start_time_doy, @end_time_doy, @start_time_year)
            .or(ransacked_people.where("DATE_PART('doy', birthday) >= ? AND DATE_PART('doy', birthday) <= ? AND DATE_PART('year', birthday) <= ?", @start_time_doy >= @end_time_doy ? @start_time_doy : 367, 366, @start_time_year))
        end

        if params[:notes]
          ransacked_notes = policy_scope(CalendarNote).ransack(params[:q], auth_object: current_user).result(distinct: true)
          ransacked_notes = ransacked_notes.where(noteable: params[:person_id]) if params[:person_id]
          @notes = ransacked_notes.where("start_time >= ? AND start_time <= ?", start_time, end_time)
            .or(ransacked_notes.where("start_time <= ? AND end_time >= ?", start_time, start_time))
        end

        if params[:person_id]
          punches = policy_scope(Person.find(params[:person_id]).time_clock_punches)
          @punches = punches.where("start_time >= ? AND end_time <= ?", start_time, end_time)
            .or(punches.where("start_time <= ? AND end_time >= ?", start_time, end_time))
        end
      end
    end
  end

  private

  # The feed's range comes from the calendar as ISO 8601 times; anything else
  # (missing, malformed, a year the database can't compare) is nil.
  def calendar_time(value)
    time = Time.zone.iso8601(value) if value.is_a?(String)
    time if time&.year&.between?(1900, 2200)
  rescue ArgumentError
    nil
  end

  # The person and team filters each name one record by id.
  def single_value?(value)
    value.nil? || value.is_a?(String)
  end
end
