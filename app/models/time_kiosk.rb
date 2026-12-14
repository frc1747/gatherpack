class TimeKiosk
  include ActiveModel::Model

  PERSON_REF_PURPOSE = :time_kiosk
  PERSON_REF_EXPIRES_IN = 5.minutes
  # Carried by the Manager window's buttons while managers need a phone code.
  MANAGER_REF_PURPOSE = :time_kiosk_manager
  MANAGER_TOOLS = %w[ punch_out_period punch_out_all ].freeze

  attr_accessor :tool, :token_value, :time_clock_period_id, :time_clock_punch_id
  attr_writer :person_ref

  def token
    @token ||= Token.find_by_rfid(token_value)
  end

  def time_clock_period
    @time_clock_period ||= TimeClockPeriod.find_by(id: time_clock_period_id)
  end

  def periods_for_token
    token&.person&.time_clock_periods
  end

  def time_clock_punch
    @time_clock_punch ||= TimeClockPunch.find_by(id: time_clock_punch_id)
  end

  # Whether a phone's clock-in code was scanned rather than a card.
  def phone_code?
    PhoneClockInCode.enabled? && PhoneClockInCode.code?(token_value)
  end

  # The person whose card or phone code was scanned. A phone code works once,
  # so it is used up the first time this is asked.
  def person
    return @person if defined?(@person)

    @person = phone_code? ? PhoneClockInCode.redeem(token_value) : token&.tokenable.then { |tokenable| tokenable if tokenable.is_a?(Person) }
  end

  def person=(person)
    @person = person
  end

  # A short-lived reference to the scanned person, carried by the profile's
  # buttons in place of their id.
  def person_ref
    @issued_person_ref ||= person&.signed_id(purpose: PERSON_REF_PURPOSE, expires_in: PERSON_REF_EXPIRES_IN)
  end

  alias_method :person_reference, :person_ref

  # The reference the Manager window's buttons carry, or nil when managers
  # need a phone code and a card was scanned.
  def manager_ref
    return person_ref unless TimeKiosk::Config.managers_need_phone_code?

    @issued_manager_ref ||= person&.signed_id(purpose: MANAGER_REF_PURPOSE, expires_in: PERSON_REF_EXPIRES_IN) if phone_code?
  end

  # The person named by the reference a profile button sent back, or nil when
  # it is missing, forged, expired or for another purpose.
  def signed_person
    return if @person_ref.blank?

    @signed_person ||= Person.find_signed(@person_ref, purpose: signed_person_purpose)
  end

  def managed_periods
    @managed_periods ||= periods_managed_by(person)
  end

  def signed_person_managed_periods
    @signed_person_managed_periods ||= periods_managed_by(signed_person)
  end

  private

  # A reference from a card scan can't run the Manager window while managers
  # need a phone code, even in a hand-built request.
  def signed_person_purpose
    MANAGER_TOOLS.include?(tool) && TimeKiosk::Config.managers_need_phone_code? ? MANAGER_REF_PURPOSE : PERSON_REF_PURPOSE
  end

  def periods_managed_by(manager)
    manager&.all_managed_teams&.map(&:time_clock_periods)&.flatten || []
  end
end
