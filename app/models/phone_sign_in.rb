# A phone that stays signed in. The phone's cookie holds a random secret that
# signs its person back in when the session has ended, and keeps the session from
# timing out. It lasts until the phone goes unused for the number of days in
# the "Keep Phones Signed In" setting.
#
# Signing out on the phone ends it, and changing the password ends it on every
# phone (see PhoneSignIn::Login). Signing out on another device doesn't: that
# is how people leave a shared computer. The hooks are in
# config/initializers/phone_sign_in.rb.
class PhoneSignIn < ApplicationRecord
  COOKIE = :phone_sign_in
  SETTING = :phone_sign_in_days
  # Phones only. Tablets and computers are often shared, so they keep the
  # ordinary idle timeout. (Android tablets leave out "Mobile".)
  PHONE = /iPhone|iPod|Android.*\bMobile\b/

  belongs_to :user

  scope :live, -> { where("last_used_at > ?", lifetime.ago) }

  class << self
    def lifetime
      Settings[SETTING].to_i.clamp(0, 3650).days
    end

    # last_used_at and the cookie's expiry are renewed at most this often:
    # daily, or more often when the lifetime is short.
    def renew_every
      [ lifetime / 24, 1.day ].min
    end

    def enabled?
      lifetime.positive?
    end

    def phone?(request)
      request.user_agent.to_s.match?(PHONE)
    end

    # Starts a sign-in for this phone and gives it the cookie. Called only when
    # someone has just signed in by password or provider.
    def start(user, request)
      return unless enabled? && phone?(request) && !user.kiosk_account?
      return if current(request)&.user == user

      where(user: user).where.not(id: live).delete_all
      secret = SecureRandom.urlsafe_base64(32)
      create!(user: user, digest: digest(secret), last_used_at: Time.current)
      write_cookie(request, secret)
    end

    # The live sign-in this browser's cookie names, if any.
    def current(request)
      return unless enabled?

      secret = request.cookie_jar.signed[COOKIE]
      return unless secret.is_a?(String) && secret.present?

      record = live.includes(:user).find_by(digest: digest(secret))
      record unless record.nil? || record.user.kiosk_account?
    end

    # Ends this browser's sign-in and clears its cookie.
    def finish(request)
      return if request.cookie_jar[COOKIE].blank?

      secret = request.cookie_jar.signed[COOKIE]
      where(digest: digest(secret)).delete_all if secret.is_a?(String)
      request.cookie_jar.delete(COOKIE)
    end

    def write_cookie(request, secret)
      request.cookie_jar.signed[COOKIE] = { value: secret, expires: lifetime.from_now, httponly: true, secure: request.ssl?, same_site: :lax }
    end

    private

    def digest(secret)
      Digest::SHA256.hexdigest(secret)
    end
  end

  # Counts as use: the days start again from now.
  def renew(request)
    return if last_used_at > self.class.renew_every.ago

    update_columns(last_used_at: Time.current)
    self.class.write_cookie(request, request.cookie_jar.signed[COOKIE])
  end

  # What a login needs to know about its phones.
  module Login
    extend ActiveSupport::Concern

    included do
      has_many :phone_sign_ins, dependent: :delete_all
      after_update -> { phone_sign_ins.delete_all }, if: :saved_change_to_encrypted_password?
    end
  end

  # Signs a phone back in from its cookie, when nothing else has.
  class Strategy < Devise::Strategies::Base
    def valid?
      request.cookie_jar[COOKIE].present?
    end

    def authenticate!
      sign_in = PhoneSignIn.current(request)
      sign_in ? success!(sign_in.user) : pass
    end

    # As for remember-me: this can happen on any GET, and clearing the CSRF
    # token would break the forms on pages already open.
    def clean_up_csrf?
      false
    end
  end
end
