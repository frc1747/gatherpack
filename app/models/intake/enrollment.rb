# What happens once an entry's person is known: applications (or, for teams
# that need no approval, memberships) for the chosen teams, people added to
# the household, and guardian links. Shared by the self-service link and the
# kiosk; the source says which made the application.
class Intake::Enrollment
  class Refused < StandardError; end

  attr_reader :entry, :registration

  def initialize(entry)
    @entry = entry
    @registration = entry.registration
  end

  def source
    entry.source_kiosk? ? :kiosk : :link
  end

  # Applies a person to the given teams (the entry's choice by default),
  # limited to the registration's teams. Already a member, already waiting,
  # or decided before: nothing new. Returns the pending applications.
  # actor: the login acting (the person themselves, or whoever adds them);
  # on teams that need no approval it decides which badges placement gives.
  def apply(person, teams = entry.teams, actor: person.user)
    teams = registration.apply_teams.where(id: Array(teams).map { |team| team.try(:id) || team })
    teams.filter_map do |team|
      next if person.memberships.exists?(team: team)

      if team.requires_approval?
        # Upstream keeps one application per person and team, whatever its
        # status, so someone denied before isn't asked again here.
        existing = team.membership_applications.find_by(person: person)
        next existing if existing&.pending?
        next if existing
        MembershipApplication.create!(person: person, team: team, registration: registration, source: source)
      else
        Membership.create!(person: person, team: team, manager: false)
        Intake::Placement.new(person: person, registration: registration, approver: actor).apply! if Intake.enabled?
        nil
      end
    end
  end

  def applicant_member!(person)
    entry.household_members.find_or_create_by!(person: person, role: :applicant) do |member|
      match = Intake.possible_match(first_name: person.first_name, last_name: person.last_name, birthday: person.birthday, except: person.id)
      member.facts = { "possible_match_id" => match&.id }.compact
    end
  end

  # Someone the entry's person adds ("Anyone else joining with them?"). The
  # same name twice in one household is refused; a match with someone
  # outside it is only noted for staff. Linked as the adder's ward through
  # the registration's guardianship type.
  def add_ward(adder:, first_name:, last_name:, birthday: nil, teams: entry.teams)
    raise Refused, "This registration doesn't take family members." unless registration.guardian_relationship_type
    first_name = first_name.to_s.strip
    last_name = last_name.to_s.strip
    raise Refused, "Enter a first and last name." if first_name.blank? || last_name.blank?
    raise Refused, "#{first_name} #{last_name} is already on this sign-up." if household_has_name?(first_name, last_name)

    Person.transaction do
      ward = Person.create!(first_name: first_name, last_name: last_name, birthday: birthday)
      match = Intake.possible_match(first_name: first_name, last_name: last_name, birthday: birthday, except: [ ward.id ] + entry.household_people.ids)
      entry.household_members.create!(person: ward, role: :ward, facts: { "possible_match_id" => match&.id }.compact)
      link_guardian(guardian: adder, ward: ward)
      apply(ward, teams, actor: adder.user)
      ward
    end
  end

  # A young person names a guardian: held on a guardian row until the
  # guardian opens their link (Intake::GuardianEmailJob sends it). One
  # request waits at a time per young person on a registration, and the
  # guardian's email can't be the young person's own or another one in the
  # household. Returns the row.
  def name_guardian(ward:, first_name:, last_name:, email:)
    raise Refused, "This registration doesn't take guardians." unless registration.guardian_relationship_type
    email = Intake.normalize_email(email)
    raise Refused, "Enter your guardian's name and email." if first_name.blank? || last_name.blank? || email.blank?
    raise Refused, "Enter a valid email." unless email.match?(URI::MailTo::EMAIL_REGEXP)
    raise Refused, "Enter your guardian's own email, not yours." if household_emails(ward).include?(email)
    if (waiting = pending_guardian_request(ward))
      raise Refused, "We're already waiting for #{waiting.facts["first_name"]} to confirm. A manager can change who we ask."
    end

    entry.household_members.create!(role: :guardian, facts: {
      "ward_id" => ward.id, "first_name" => first_name.to_s.strip.first(100), "last_name" => last_name.to_s.strip.first(100), "email" => email
    })
  end

  # A manager corrects the email of a guardian request that isn't
  # confirmed yet. The old link stops working; the caller sends a new one.
  def correct_guardian_email(row, email)
    email = Intake.normalize_email(email)
    raise Refused, "That request is already confirmed." if row.guardian_confirmed_at
    raise Refused, "A manager confirms this guardian; there's no email to change." if row.facts["manager_confirms"]
    raise Refused, "Enter a valid email." unless email.match?(URI::MailTo::EMAIL_REGEXP)
    raise Refused, "That's #{row.ward.first_name}'s own email or another one in their household." if household_emails(row.ward).include?(email)
    row.update!(facts: row.facts.merge("email" => email), token_digest: nil, token_expires_at: nil)
    row
  end

  # A manager links a person already on file as a young person's guardian,
  # on the young person's waiting request or a new one. Only with a type the
  # manager may add (Intake::Registration#guardian_type_addable_by?), so an
  # admin-only or consented type set by an admin still needs an admin here.
  def link_existing_guardian(ward:, guardian:, by:, row: nil)
    type = registration.guardian_relationship_type
    raise Refused, "This registration doesn't take guardians." unless type
    if type.guardianship? && !registration.guardian_type_addable_by?(type, by)
      raise Refused, "Only an admin can link guardians with #{type.identifier_name}."
    end
    # One transaction, so a refused link leaves no new request behind.
    Person.transaction do
      row ||= pending_guardian_request(ward) || entry.household_members.create!(role: :guardian,
        facts: { "ward_id" => ward.id, "first_name" => guardian.first_name, "last_name" => guardian.last_name })
      confirm_guardian(row, guardian, linked_by: by)
      row
    end
  end

  # An unconfirmed guardian request for this young person on any of the
  # registration's entries.
  def pending_guardian_request(ward)
    Intake::HouseholdMember.unconfirmed_guardians.joins(:entry).where(intake_entries: { registration_id: registration.id })
      .detect { |row| row.facts["ward_id"] == ward.id }
  end

  # The guardian opened their link (or a manager linked them). An existing
  # login is linked; otherwise a person and login are made (the caller sets
  # the password). The young person can't confirm for themselves.
  def confirm_guardian(row, guardian, linked_by: nil)
    ward = row.ward
    raise Refused, "This link is for a guardian, not for #{ward&.first_name}." if guardian.nil? || ward.nil? || guardian == ward
    raise Refused, "This registration no longer links guardians." unless registration.guardian_relationship_type

    Person.transaction do
      link_guardian(guardian: guardian, ward: ward, created_by: linked_by)
      facts = linked_by ? row.facts.merge("linked_by_id" => linked_by.id) : row.facts
      row.update!(person: guardian, guardian_confirmed_at: Time.current, token_digest: nil, facts: facts)
      # Placement adds guardians on approval; one who confirms afterwards
      # joins the guardian teams now.
      if Intake.enabled? && ward.membership_applications.approved.exists?(registration: registration)
        Intake::Placement.new(person: ward, registration: registration).add_guardians_to_teams
      end
    end
  end

  # The guardianship tie. Intake makes it from the household's shape or a
  # guardian's own confirmation (or a registration manager's link), never
  # from a member typing it. It is saved with validations on, except the
  # type's "added by" rule, which can't hold before approval puts the two
  # people on a team (Intake::RegistrationTie explains the one exception).
  # The tie is recorded as made by the registration's creator, or the
  # linking manager. A type that stopped being a guardianship links no one,
  # and a tie the other rules refuse is refused here.
  def link_guardian(guardian:, ward:, created_by: nil)
    type = registration.guardian_relationship_type
    return if type.nil? || guardian.nil? || ward.nil? || guardian == ward
    unless type.guardianship?
      raise Refused, "#{guardian.first_name} couldn't be linked as #{ward.first_name}'s guardian: " \
        "the registration's guardian type no longer makes guardians. A manager or admin can check it."
    end
    return if Relationship.exists?(relationship_type: type, parent: guardian, child: ward)
    relationship = Relationship.new(relationship_type: type, parent: guardian, child: ward)
    relationship.created_by = created_by || registration.created_by
    relationship.intake_registration = registration
    return if relationship.save

    raise Refused, "#{guardian.first_name} couldn't be linked as #{ward.first_name}'s guardian: " \
      "#{relationship.errors.full_messages.uniq.to_sentence.downcase_first}. A manager or admin can check the registration's guardian type."
  end

  private

  def household_emails(ward)
    people = entry.household_people.to_a + [ ward, entry.person ].compact
    emails = User.where(id: people.map(&:user_id).compact).pluck(:email)
    emails << entry.email
    emails.compact.map { |email| Intake.normalize_email(email) }.uniq
  end

  def household_has_name?(first_name, last_name)
    key = [ first_name.downcase, last_name.downcase ]
    names = entry.household_people.pluck(:first_name, :last_name).map { |f, l| [ f.to_s.strip.downcase, l.to_s.strip.downcase ] }
    names << [ entry.first_name.to_s.strip.downcase, entry.last_name.to_s.strip.downcase ]
    names.include?(key)
  end
end
