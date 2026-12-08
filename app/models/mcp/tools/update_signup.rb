# Changes a sign-up's details. The sheet must pass SignupSheetPolicy#show? (SignupsController
# set_signup_sheet; an organizer always does). The pages split by who is asking, and this
# follows SignupPolicy#update?.
#
# With update? (the viewer's own or a relative's, active, sheet open, before the cutoff) it
# mirrors SignupsController#update: quantity, answer, note, person_id and on_behalf_of_id,
# through Signup#change!, which checks the new taker's rules and the slot. The page asks
# "Who is this for?" (on_behalf_of_id) and "Who's doing it?" (doer_ids); this keeps its own
# two fields, on_behalf_of_id for the first and person_id for the second, and checks them
# by the page's rules: the page's check_choices!, private to that controller, is reproduced
# here, as organizers pass Signup#change!'s own check. A taker must be someone the viewer
# may sign up at the position (SignupSheet#may_sign_up?), and who it's for an answer to
# "Who is this for?" there, or anyone in the audience on a sheet open to anyone
# (SignupSheet#on_behalf_of_choices_for with the position). on_behalf_of_id blank is the
# person taking the place, and a new taker with no on_behalf_of_id takes that too, as
# picking someone for both questions does on the page. The page has no blank person_id;
# this refuses it by name.
#
# Otherwise, with SignupPolicy#place?, it mirrors RosterSignupsController#update
# (set_signup): quantity, answer and note. That page drops person_id and on_behalf_of_id,
# so this refuses them by name.
#
# A quantity on a people position is dropped by the member page (detail_params) and fails
# validation on the roster; this refuses it by name on both. What isn't sent stays as it
# is, as the pages' forms send the current values back. move_signup changes the slot.
#
# The result is what get_signup_sheet shows the viewer. An organizer gets the roster row.
# Anyone else gets on_behalf_of only if involved in the sign-up, as remove_signup does, and no
# note. Either comes back when the call just set it, so a client can confirm its own change.
class Mcp::Tools::UpdateSignup < Mcp::Tool
  include Mcp::Tools::SignupRosterFormat

  DETAILS = %w[quantity answer note person_id on_behalf_of_id].freeze
  MAX_QUANTITY = 2_147_483_647

  tool_name "update_signup"
  description "Change a sign-up's quantity, answer, note, who takes the place or whose behalf it's on, as the sign-up's Change page or the roster's Edit does; only what you send changes. " \
    "You can change your own and those of people you may sign up, until the sheet's cutoff; an organizer can change any on their sheet, but person_id and on_behalf_of_id only on a sign-up they could change on the Change page. " \
    "Anyone else in view gets \"Not allowed\", a sheet you can't see \"Not found\"."
  scope :write
  feature :signups
  mask_argument :answer, :note
  input_schema(
    properties: {
      signup_id: { type: "string", description: "The sign-up's ID (sup_)" },
      quantity: { type: "integer", minimum: 1, maximum: MAX_QUANTITY, description: "How many, on an item position only" },
      answer: { type: "string", description: "The answer to the position's question; an empty string clears it" },
      note: { type: "string", description: "A note for the organizers; an empty string clears it" },
      person_id: { type: "string", description: "Who takes the place (per_), as the page's \"Who's doing it?\": yourself or someone you may sign up. Unless on_behalf_of_id is sent, it's then for them" },
      on_behalf_of_id: { type: %w[string null], description: "Who the sign-up is for (per_), as the page's \"Who is this for?\"; null or empty for the person taking the place" }
    },
    required: %w[signup_id],
    closed: true
  )
  output_schema(RESULT_SCHEMA)

  def call(signup_id:, **details)
    signup = ctx.find(Signup.all, signup_id)
    sheet = signup.signup_sheet
    not_found! unless ctx.allowed?(sheet, :show?)

    member = ctx.allowed?(signup, :update?)
    ctx.authorize!(signup, :place?) unless member

    invalid_argument!("Give at least one of #{DETAILS.to_sentence(last_word_connector: " or ")}") if details.empty?
    unless member
      refused = details.keys & %i[ person_id on_behalf_of_id ]
      raise Mcp::NotAllowed, "Not allowed: #{refused.to_sentence}. The roster can't change who takes a sign-up or whose behalf it's on" if refused.any?
    end
    invalid_argument!("person_id can't be blank") if details.key?(:person_id) && details[:person_id].blank?
    invalid_argument!("quantity is only for item positions") if details.key?(:quantity) && !signup.signup_slot.items?

    changes = details.slice(:quantity, :answer, :note)
    changes[:person] = taker(signup, sheet, details[:person_id]) if details.key?(:person_id)
    if details.key?(:on_behalf_of_id)
      changes[:on_behalf_of] = on_behalf_of(signup, sheet, details[:on_behalf_of_id], changes[:person] || signup.person)
    elsif changes[:person] && changes[:person] != signup.person
      changes[:on_behalf_of] = changes[:person]
    end
    signup.assign_attributes(changes)
    check_choices!(signup, sheet) if member

    signup.change!(by: ctx.person, **changes)
    changed!(signup)
    result(signup, sheet, details)
  rescue ActiveRecord::RecordInvalid => e
    invalid_argument!(e.record.errors.full_messages.to_sentence)
  end

  private

  # The form's choices, then anyone the viewer can see, whom check_choices! then refuses;
  # anyone else is "Not found". The current one stays allowed, as the form keeps it offered
  # (signups/_form).
  def taker(signup, sheet, id)
    return signup.person if signup.person.neat_id == id

    Mcp.find_by_neat_id(sheet.takers_for(ctx.person), id) || ctx.find(Person, id)
  end

  # Who it's for: the page's answers to "Who is this for?" (and the audience on sheets open
  # to anyone), then anyone the viewer can see, whom check_choices! then refuses.
  def on_behalf_of(signup, sheet, id, taker)
    return taker if id.blank?
    return signup.on_behalf_of if signup.on_behalf_of&.neat_id == id

    Mcp.find_by_neat_id(sheet.on_behalf_of_choices_for(ctx.person, position: signup.signup_position), id) || ctx.find(Person, id)
  end

  # SignupsController#check_choices!, for a sign-up that already exists.
  def check_choices!(signup, sheet)
    position = signup.signup_position
    new_taker = signup.person_id_changed?
    problems = []
    problems << "You can't sign up #{signup.person.identifier_name} on this sheet" if new_taker && !sheet.may_sign_up?(ctx.person, signup.person, position)
    if (new_taker || signup.on_behalf_of_id_changed?) && !sheet.on_behalf_of_choices_for(ctx.person, position: position).exists?(id: signup.on_behalf_of_id)
      problems << "You can't sign up on behalf of #{signup.on_behalf_of.identifier_name}"
    end
    invalid_argument!(problems.to_sentence) if problems.any?
  end

  def result(signup, sheet, details)
    return roster_result(signup) if ctx.allowed?(sheet, :roster?)

    json = signup_json(signup, status: true).merge(signup_context(signup))
    json[:on_behalf_of] = person_json(signup.on_behalf_of || signup.person) if involved?(signup) || details.key?(:on_behalf_of_id) || signup.saved_change_to_on_behalf_of_id?
    json[:note] = signup.note.presence if details.key?(:note)
    json
  end
end
