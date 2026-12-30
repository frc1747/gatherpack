# Phones that stay signed in (see PhoneSignIn). Off while the setting is 0.
Rails.application.config.to_prepare do
  Settings.register(PhoneSignIn::SETTING, :integer, "Keep Phones Signed In (days)", "0", "Signing In",
    "Someone who signs in on a phone stays signed in until they sign out on it, change their password, or don't use it for this many days. Computers and tablets still sign out when left idle. 0 turns this off.")

  User.include(PhoneSignIn::Login)
  Warden::Strategies.add(:phone_sign_in, PhoneSignIn::Strategy)

  # Devise skips the sign-out when the session has already ended, which would
  # leave the phone's sign-in to sign the person straight back in.
  Devise::SessionsController.prepend_before_action -> { PhoneSignIn.finish(request) }, only: :destroy

  # Devise turns signed-in people away from these pages, but asks only the
  # session and remember-me. Sign the phone in first, or it would show a form
  # that can't be used.
  signed_out_only = { Devise::SessionsController => %i[ new create ], Devise::PasswordsController => %i[ new create edit update ],
                      Devise::RegistrationsController => %i[ new create ] }
  signed_out_only.each do |controller, actions|
    controller.prepend_before_action -> { warden.authenticate(:phone_sign_in, scope: :user) }, only: actions
  end

  if defined?(GatherPack::PersonMerge)
    GatherPack::PersonMerge.register :phone_sign_ins, :user_id, action: :delete, owner: :user, label: "Phones signed in"
  end
end

# Last, so a password being typed always decides first.
Devise.setup do |config|
  config.warden { |manager| manager.default_strategies(scope: :user).push(:phone_sign_in) }
end

# Ahead of Devise's idle timeout, which this skips on a phone that stays
# signed in.
Warden::Manager.prepend_after_set_user do |user, warden, options|
  next unless options[:scope] == :user && warden.request.cookie_jar[PhoneSignIn::COOKIE].present?

  sign_in = PhoneSignIn.current(warden.request)
  if sign_in && sign_in.user_id == user.id
    warden.env["devise.skip_timeout"] = true
    sign_in.renew(warden.request)
  end
end

# Someone just signed in by password or provider. Not from a remember-me
# cookie: a copied one shouldn't turn into a sign-in that outlives it.
Warden::Manager.after_set_user except: :fetch do |user, warden, options|
  next unless options[:scope] == :user && options[:store] != false && warden.authenticated?(:user)
  next if warden.winning_strategy.is_a?(Devise::Strategies::Rememberable)

  PhoneSignIn.start(user, warden.request)
end

Warden::Manager.before_logout do |_user, warden, options|
  PhoneSignIn.finish(warden.request) if options[:scope] == :user
end
