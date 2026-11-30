class PeopleController < InternalController
  before_action :set_person, only: %i[ show edit update destroy impersonate recent_activity calendar statistics relationships teams ]

  # GET /people
  def index
    @q = policy_scope(Person).ransack(params[:q], auth_object: current_user)
    @q.sorts = "last_name asc" if @q.sorts.empty?
    @people = @q.result(distinct: true).order(last_name: :asc, first_name: :asc).page(params[:page])
  end

  # GET /people/1
  def show
    @teams = @person.all_ancestor_teams.includes(:team_type).order('team_type.name': :asc, name: :asc)
    @linkable_team_ids = policy_scope(Team).where(id: @teams.map(&:id)).ids
    @badges = policy_scope(@person.badges).order(name: :asc)
    @tokens = policy_scope(@person.tokens).order(value: :asc)
    @ledgers = policy_scope(@person.ledgers).order(name: :asc)
    @relationships = policy_scope(@person.relationships).includes(:relationship_type).order('relationship_type.parent_label': :asc, 'relationship_type.child_label': :asc, created_at: :asc)
    @time_clocks = policy_scope(@person.time_clock_punches).order(time_clock_period_id: :asc).map do |punch|
      Hash[TimeClockPeriod.find_by_id(punch.time_clock_period_id), punch.hours]
    end.reduce do |a, b|
      a.merge(b) { |_, c, d| c + d }
    end
  end

  # GET /people/new
  def new
    @person = authorize Person.new
    @person.user = User.new
  end

  # GET /people/1/edit
  def edit
    if @person.user.nil?
      @person.user = User.new
    end
  end

  # POST /people
  def create
    @person = authorize Person.new(person_params)
    @person.assign_field_values(person_field_value_params, acting: current_user.person)

    if @person.save
      if @person.email
        pw = Spicy::Proton.pair
        User.create(email: @person.email, person: @person, password: pw)
        flash[:info] = "User was successfully created, password set to #{pw}"
      end
      redirect_to @person, notice: "Person was successfully created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  # PATCH/PUT /people/1
  def update
    @person.assign_attributes(person_params)
    @person.assign_field_values(person_field_value_params, acting: current_user.person)
    if @person.save
      redirect_to @person, notice: "Person was successfully updated.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  # DELETE /people/1
  def destroy
    @person.destroy!
    redirect_to people_url, notice: "Person was successfully destroyed.", status: :see_other
  end

  def impersonate
    user = @person.user
    begin_impersonation(user)
    redirect_to safe_back_location
  end

  # Always allowed: it only returns an impersonating admin to themselves.
  def stop_impersonating
    skip_authorization
    end_impersonation("stopped")
    redirect_to safe_back_location
  end

  def recent_activity
    @upcoming_events = policy_scope(@person.events).upcoming
    @recent_punches = policy_scope(@person.time_clock_punches).order(start_time: :desc).first(10)
    @recent_notes = policy_scope(@person.calendar_notes).order(start_time: :desc).first(3)
  end

  def calendar
  end

  # Totals count only the punches, events and periods the viewer may see, so
  # the page shows no more of someone's attendance than the person page does.
  def statistics
    punches = policy_scope(@person.time_clock_punches)
    checkins = @person.checkins.where(event: policy_scope(Event))
    @show_punches = @person == current_user.person || punches.exists?
    @hours = punches.sum(&:hours)
    @checkin_count = checkins.count
    @periods = policy_scope(@person.current_time_clock_periods).map do |period|
      {
        period: period,
        hours: punches.where(time_clock_period: period).sum(&:hours),
        checkin_count: checkins.joins(:event).where(event: { time_clock_period: period }).count
      }
    end
  end

  def relationships
  end

  def teams
  end

  private
    # Use callbacks to share common setup or constraints between actions.
    def set_person
      @person = authorize policy_scope(Person).find(params[:id])
    end

    # Only allow a list of trusted parameters through. Linking to a User is
    # admin-only. Managers may also assign teams and badges, but only ones they
    # control; memberships and badges outside that are left untouched.
    def person_params
      return {} if @person&.persisted? && !policy(@person).update_profile?

      # Built-in details (phone, birthday, ...) arrive as person_field_values.
      fields = [ :first_name, :last_name, :display_name, :avatar, :bio, :email ]
      if current_user.admin?
        fields += [ :user_id, team_ids: [], badge_ids: [] ]
      elsif @person && current_user.person&.can_manage(@person)
        fields += [ team_ids: [], badge_ids: [] ]
      end
      permitted = params.require(:person).permit(*fields)
      current_user.admin? ? permitted : limit_to_manageable(permitted)
    end

    # Only the person fields this user can write; anything else is dropped.
    def person_field_value_params
      keys = policy(@person).writable_person_fields.map { |field| field.type_multi_select? ? { field.key => [] } : field.key }
      values = params.dig(:person, :person_field_values)
      values.respond_to?(:permit) ? values.permit(*keys).to_h : {}
    end

    def limit_to_manageable(permitted)
      if permitted.key?(:team_ids)
        manageable = current_user.person.all_managed_teams.pluck(:id)
        permitted[:team_ids] = merge_manageable_ids(@person.team_ids, permitted[:team_ids], manageable)
      end
      if permitted.key?(:badge_ids)
        permitted[:badge_ids] = limit_badge_ids(permitted[:badge_ids].compact_blank)
      end
      permitted
    end

    # Giving a badge and taking one away are checked separately: someone may be
    # allowed to drop a badge they can't give. Badges held and asked for stay.
    def limit_badge_ids(requested)
      current = @person.badge_ids
      badges = policy_scope(Badge).to_a
      givable = badges.select { |badge| badge_assignment_policy(badge).create? }.map(&:id)
      removable = badges.select { |badge| current.include?(badge.id) && badge_assignment_policy(badge).destroy? }.map(&:id)
      (requested & (givable | current)) | (current - removable)
    end

    def badge_assignment_policy(badge)
      BadgeAssignmentPolicy.new(current_user, BadgeAssignment.new(badge: badge, person: @person))
    end

    # Apply the requested ids only within the manageable set, and keep whatever
    # the person already has outside it.
    def merge_manageable_ids(current, requested, manageable)
      (requested.compact_blank & manageable) | (current - manageable)
    end
end
