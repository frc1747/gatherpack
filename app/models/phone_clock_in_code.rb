# A code a signed-in person's phone shows the time kiosk in place of a card. It
# names no one, works once, and lasts a minute; only its digest is stored.
#
# The code uses capital letters and digits only, so a scanner that types like
# a keyboard can't garble it, and the QR code stays small.
class PhoneClockInCode < ApplicationRecord
  PREFIX = "GPC"
  # RFC 4648 base32.
  ALPHABET = [ *"A".."Z", *"2".."7" ].freeze
  RANDOM_LENGTH = 26 # 130 bits
  FORMAT = /\A#{PREFIX}[A-Z2-7]{#{RANDOM_LENGTH}}\z/

  # How long a code works, and how often the phone asks for a new one. They
  # overlap, so a code scanned just as the screen changes still works.
  LIFETIME = 60.seconds
  REFRESH_EVERY = 30.seconds
  # The page stops asking after this long, so one left open doesn't keep
  # showing codes or hold off the idle sign-out.
  SHOW_FOR = 5.minutes

  belongs_to :person

  # The code itself, only on the record just issued.
  attr_accessor :code

  scope :live, -> { where("expires_at > ?", Time.current) }

  def self.enabled?
    GatherPack::Features.enabled?(:time_tracking) && GatherPack::Features.enabled?(:phone_clock_in)
  end

  # Whether a scanned value is a phone code rather than a card. Caps Lock on
  # the kiosk computer flips the case of what a scanner types.
  def self.code?(value)
    normalize(value).match?(FORMAT)
  end

  # A new code for the person. Returns the code itself, which isn't kept.
  def self.issue!(person)
    issue_record!(person).code
  end

  # The same, returning the record, whose id the phone uses to ask whether the
  # code was scanned.
  def self.issue_record!(person)
    where(person: person).where.not(id: live).delete_all
    code = PREFIX + Array.new(RANDOM_LENGTH) { ALPHABET.sample(random: SecureRandom) }.join
    create!(person: person, digest: digest(code), expires_at: LIFETIME.from_now, code: code)
  end

  # Whether the kiosk has used up any of the person's codes with these ids. A
  # scan deletes the code, so one that is gone was scanned; ask only about
  # codes that haven't run out.
  def self.scanned?(person, ids)
    ids = Array(ids).uniq
    ids.any? && where(person: person, id: ids).count < ids.size
  end

  # Uses the code up and returns whose it is, or nil when it is unknown, expired
  # or already used. The delete decides, so two kiosks scanning one code at
  # the same moment can't both accept it.
  def self.redeem(value)
    record = live.find_by(digest: digest(normalize(value)))
    record.person if record && where(id: record.id).delete_all == 1
  end

  # Whether to offer the code in the menu: the person has a time period to
  # clock in to now, or is clocked in. The page itself works either way.
  def self.offered_to?(person)
    return false unless enabled? && person

    TimeKiosk::AutoClockIn.periods_for(person).exists? || person.time_clock_punches.exists?(end_time: nil)
  end

  def self.normalize(value)
    value.to_s.strip.upcase
  end

  def self.digest(code)
    Digest::SHA256.hexdigest(code)
  end
  private_class_method :normalize, :digest
end
