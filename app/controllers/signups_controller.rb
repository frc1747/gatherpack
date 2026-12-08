# Members taking, changing and cancelling places on a sheet. Every placement
# goes through Signup.place! or Signup#change!, which check capacity, rules
# and who may be signed up; organizers add and move people from the roster.
class SignupsController < InternalController
  include SignupsFeature

  before_action :set_signup_sheet
  before_action :set_signup, only: %i[ edit update destroy ]

  helper_method :for_choices, :doer_choices, :someone_else_offered?, :someone_else_picked?, :someone_else_person

  # The "Who is this for?" answer that opens the picker on sheets open to
  # anyone.
  SOMEONE_ELSE = "someone_else".freeze

  # GET /signup_sheets/1/signups/new?slot_id=...
  def new
    @slot = find_slot(params[:slot_id])
    for_person = for_choices.first || signer
    @signup = Signup.new(signup_slot: @slot, person: default_doer(for_person), signed_up_by: signer, on_behalf_of: for_person)
    authorize @signup, :create?

    respond_to do |format|
      format.html
      # The on-behalf-of picker's type-to-search results. Picking a name
      # searches once more, often while the form is being submitted; if that
      # answer arrived after the sign-up's, its session cookie (from before the
      # sign-up) would replace the new one and drop "You're signed up". A
      # search changes nothing in the session, so it doesn't send it back.
      format.turbo_stream do
        request.session_options[:skip] = true
        @on_behalf_of_matches = on_behalf_of_matches(params[:q])
      end
    end
  end

  # POST /signup_sheets/1/signups
  def create
    @slot = find_slot(params.dig(:signup, :signup_slot_id))
    on_behalf_of = chosen_for || for_choices.first || signer
    taker = chosen_doer(on_behalf_of)
    @signup = authorize Signup.new(signup_slot: @slot, person: taker, signed_up_by: signer, on_behalf_of: on_behalf_of, **detail_params), :create?
    return render_search(:new) if params[:find].present?

    check_choices!(@signup)

    @signup = Signup.place!(slot: @slot, person: taker, signed_up_by: signer, on_behalf_of: on_behalf_of, **detail_params)
    redirect_to signup_sheet_path(@signup_sheet), notice: "You're signed up for #{@slot.signup_position.name}.", status: :see_other
  rescue ActiveRecord::RecordInvalid => e
    @signup = e.record
    render :new, status: :unprocessable_entity, formats: :html
  end

  # GET /signup_sheets/1/signups/1/edit
  def edit
  end

  # PATCH/PUT /signup_sheets/1/signups/1
  def update
    changes = detail_params
    if (on_behalf_of = chosen_for)
      changes[:on_behalf_of] = on_behalf_of
      changes[:person] = chosen_doer(on_behalf_of)
    end

    @signup.assign_attributes(changes)
    return render_search(:edit) if params[:find].present?

    check_choices!(@signup)
    @signup.change!(by: signer, **changes)
    redirect_to signup_sheet_path(@signup_sheet), notice: "Your sign-up was changed.", status: :see_other
  rescue ActiveRecord::RecordInvalid
    render :edit, status: :unprocessable_entity, formats: :html
  end

  # DELETE /signup_sheets/1/signups/1
  # Cancels the sign-up; it stays on the roster as cancelled.
  def destroy
    @signup.cancel!
    notice = @signup.person_id == signer&.id ? "Your sign-up was cancelled." : "#{helpers.signup_taker_name(@signup)}'s place was cancelled."
    redirect_to signup_sheet_path(@signup_sheet), notice: notice, status: :see_other
  end

  private
    def set_signup_sheet
      @signup_sheet = authorize SignupSheet.find(params[:signup_sheet_id]), :show?
    end

    def set_signup
      @signup = @signup_sheet.signups.find(params[:id])
      @slot = @signup.signup_slot
      authorize @signup, action_name == "destroy" ? :destroy? : :update?
    end

    def find_slot(id)
      @signup_sheet.signup_slots.where(disabled: false).includes(:signup_position, :event).find(id)
    end

    def signer
      current_user.person
    end

    def position
      @slot.signup_position
    end

    # The answers to "Who is this for?", the signer first when they're one
    # (SignupSheet#for_choices_for).
    def for_choices
      @for_choices ||= @signup_sheet.for_choices_for(signer, position)
    end

    # The answers to "Who's doing it?" when the sign-up is for this person:
    # each of them and the signer who could take the place. Empty when the
    # signer brings it (items) or it's for the signer.
    def doer_choices(for_person)
      return [] if position.items? || for_person.nil? || for_person == signer

      [ for_person, signer ].select { |someone| can_take_place?(someone) }
    end

    # In the audience through the signer, and passing the position's rules.
    def can_take_place?(someone)
      @can_take_place ||= {}
      @can_take_place.fetch(someone.id) do
        @can_take_place[someone.id] = @signup_sheet.takers_for(signer).exists?(id: someone.id) && position.eligible?(someone, @slot.event, viewer: signer)
      end
    end

    # "Someone else…" (covering for another family) on sheets open to
    # anyone: always for items, which the signer brings; for a place only
    # when the signer could take it.
    def someone_else_offered?
      @signup_sheet.on_behalf_of_anyone? && (position.items? || can_take_place?(signer))
    end

    # Whether "Someone else…" is the answer to show: it was posted (with or
    # without a name), or the sign-up is for someone who isn't another
    # answer.
    def someone_else_picked?(signup)
      return false unless someone_else_offered?
      return true if someone_else_posted?

      signup.on_behalf_of.present? && for_choices.exclude?(signup.on_behalf_of)
    end

    def someone_else_posted?
      signup_params[:on_behalf_of_id] == SOMEONE_ELSE
    end

    # Who the picker is filled in with when "Someone else…" is shown: the
    # person the sign-up is for, unless "Someone else…" was posted without
    # a name.
    def someone_else_person(signup)
      return if someone_else_posted? && signup_params[:someone_else_id].blank?

      signup.on_behalf_of if someone_else_picked?(signup)
    end

    # Who takes the place (or brings the items) when the sign-up is for this
    # person: the answer to "Who's doing it?"; an edited sign-up's person
    # while it stays for the same person; the signer for items, their own
    # sign-up, or someone picked by name (covering for them); otherwise the
    # person it's for if they can take the place.
    def chosen_doer(for_person)
      picked = signup_params.dig(:doer_ids, for_person.id).presence unless position.items? || someone_else_posted?
      return Person.find(picked) if picked
      return @signup.person if @signup&.persisted? && @signup.on_behalf_of_id == for_person.id
      return signer if position.items? || for_person == signer
      return signer if (someone_else_posted? || for_choices.exclude?(for_person)) && can_take_place?(signer)

      default_doer(for_person)
    end

    # The person it's for if they can take the place; else the signer if
    # they can. If neither can, whichever rule reason applies shows on
    # saving: the person it's for when the signer could sign them up (in the
    # audience), otherwise the signer's.
    def default_doer(for_person, choices = doer_choices(for_person))
      return signer if position.items? || for_person == signer
      return choices.first if choices.any?
      return signer if can_take_place?(signer)

      @signup_sheet.takers_for(signer).exists?(id: for_person.id) ? for_person : signer
    end

    # The answer to "Who is this for?", or the person picked after "Someone
    # else…".
    def chosen_for
      id = signup_params[:on_behalf_of_id]
      id = signup_params[:someone_else_id] if id == SOMEONE_ELSE
      Person.find(id) if id.present?
    end

    # The member pages only take people the signer could sign up themselves,
    # organizers included (Signup.place! lets organizers place anyone; they
    # do that from the roster). Raises ActiveRecord::RecordInvalid with the
    # reason.
    def check_choices!(signup)
      new_taker = signup.new_record? || signup.person_id_changed?
      problems = []
      problems << "Pick who it's for" if someone_else_posted? && signup_params[:someone_else_id].blank?
      problems << "You can't sign up #{signup.person.identifier_name} on this sheet" if new_taker && !@signup_sheet.may_sign_up?(signer, signup.person, position)
      if (new_taker || signup.on_behalf_of_id_changed?) && !@signup_sheet.on_behalf_of_choices_for(signer, position: position).exists?(id: signup.on_behalf_of_id)
        problems << "You can't sign up on behalf of #{signup.on_behalf_of.identifier_name}"
      end
      problems.each { |problem| signup.errors.add(:base, problem) }
      raise ActiveRecord::RecordInvalid, signup if problems.any?
    end

    # People the sign-up could be on behalf of whose names match what was
    # typed, a few letters at least, for the picker on sheets open to anyone.
    # The other answers to "Who is this for?" are left out.
    def on_behalf_of_matches(query)
      query = query.to_s.strip
      return Person.none if query.length < 2

      @signup_sheet.on_behalf_of_choices_for(signer, position: position).where.not(id: for_choices.map(&:id))
        .ransack(first_name_or_last_name_or_display_name_cont: query).result
        .order(:last_name, :first_name).limit(10)
    end

    # Without JavaScript the picker is a plain search: Find shows the form
    # again with the matches to choose from, saving nothing.
    def render_search(template)
      @on_behalf_of_matches = on_behalf_of_matches(params[:on_behalf_of_search]).to_a
      render template, formats: :html
    end

    # The fields that fit the position's kind: a quantity for items.
    def detail_params
      details = signup_params.slice(:answer, :note).to_h.symbolize_keys
      details[:quantity] = signup_params[:quantity] if @slot.items?
      details
    end

    def signup_params
      params.fetch(:signup, {}).permit(:signup_slot_id, :on_behalf_of_id, :someone_else_id, :quantity, :answer, :note, doer_ids: {})
    end
end
