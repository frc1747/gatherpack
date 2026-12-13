# Phones that stay signed in (see PhoneSignIn). Off while the setting is 0.
Rails.application.config.to_prepare do
  Settings.register(PhoneSignIn::SETTING, :integer, "Keep Phones Signed In (days)", "0", "Signing In",
    "Someone who signs in on a phone stays signed in until they sign out on it, change their password, or don't use it for this many days. Computers and tablets still sign out when left idle. 0 turns this off.")

  User.include(PhoneSignIn::Login)
  Warden::Strategies.add(:phone_sign_in, PhoneSignIn::Strategy)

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
