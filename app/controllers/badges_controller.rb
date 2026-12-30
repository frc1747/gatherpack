class BadgesController < InternalController
  REFUSED_HOLDERS_ALERT = "Some people weren't added: you can't give them this badge. Only admins can give a badge to themselves.".freeze

  before_action :set_badge, only: %i[ show edit update destroy ]

  # GET /badges
  def index
    @q = policy_scope(Badge).ransack(params[:q])
    @q.sorts = "name asc" if @q.sorts.empty?
    @badges = @q.result(distinct: true).order(name: :asc).includes(:people).page(params[:page])
  end

  # GET /badges/1
  def show
  end

  # GET /badges/new
  def new
    @badge = authorize Badge.new
  end

  # GET /badges/1/edit
  def edit
  end

  # POST /badges
  def create
    # Read once: with @badge set, badge_params asks whether it may be changed.
    attributes = badge_params
    @badge = authorize Badge.new(attributes.except(:person_ids))
    @badge.assign_attributes(holder_params(attributes))

    if @badge.save
      redirect_to @badge, notice: "Badge was successfully created.", alert: @refused_holders_alert
    else
      render :new, status: :unprocessable_entity
    end
  end

  # PATCH/PUT /badges/1
  def update
    # A new team or permission must still leave the badge one the user manages.
    @badge.assign_attributes(badge_params.except(:person_ids))
    authorize @badge

    if @badge.update(holder_params(badge_params))
      redirect_to @badge, notice: "Badge was successfully updated.", alert: @refused_holders_alert, status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  # DELETE /badges/1
  def destroy
    @badge.destroy!
    redirect_to badges_url, notice: "Badge was successfully destroyed.", status: :see_other
  end

  private
    # Use callbacks to share common setup or constraints between actions.
    def set_badge
      @badge = authorize policy_scope(Badge).find(params[:id])
    end

    # Only allow a list of trusted parameters through. Only those who may
    # create the badge, or manage it, change anything about it; members take
    # a badge through its assignments instead.
    def badge_params
      return {} unless @badge ? policy(@badge).update? : policy(Badge).new?

      params.require(:badge).permit(:name, :description, :color, :short, :badge_type_id, :team_id, :permission, person_ids: [])
    end

    # The holders to save. With the badges_managers_only setting on, each person
    # being added needs the same permission as an assignment of their own, and
    # the rest are left off. Current holders aren't being added.
    def holder_params(attributes)
      holders = attributes.slice(:person_ids)
      return holders unless Settings[:badges_managers_only] && holders.key?(:person_ids)

      # Cast as the association will, so an id written differently still matches.
      ids = holders[:person_ids].compact_blank.map { |id| Person.type_for_attribute(:id).cast(id) }
      # An id that isn't one casts to nil, which the association would skip,
      # dropping holders; refuse it as the association does the id as sent.
      raise ActiveRecord::RecordNotFound, "Couldn't find every person in person_ids" if ids.include?(nil)

      # A stand-in, so checking doesn't build assignments onto @badge.
      badge = Badge.new(team_id: @badge.team_id, permission: @badge.permission)
      refused = Person.where(id: ids - @badge.person_ids).reject do |person|
        BadgeAssignmentPolicy.new(current_user, BadgeAssignment.new(badge: badge, person: person)).create?
      end
      @refused_holders_alert = REFUSED_HOLDERS_ALERT if refused.any?
      holders.merge(person_ids: ids - refused.map(&:id))
    end
end
