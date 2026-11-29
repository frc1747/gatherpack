# Limits on the OAuth endpoints, per client IP (see OauthRateLimits). Each limit
# is prepended to run before the controller's other callbacks, so this file must
# load after any initializer that prepends one, as
# oauth_authorization_return.rb does.
Rails.application.config.to_prepare do
  # Declared once per class, or a second run without a class reload would count
  # each request twice.
  next if Doorkeeper::TokensController < OauthRateLimits

  Doorkeeper::TokensController.include(OauthRateLimits)
  %i[create revoke introspect].each do |action|
    Doorkeeper::TokensController.rate_limit_oauth action, to: 20, name: action.to_s, with: :oauth_request_rate_limited
  end

  Doorkeeper::TokenInfoController.include(OauthRateLimits)
  Doorkeeper::TokenInfoController.rate_limit_oauth :show, to: 20, name: "token_info", with: :oauth_request_rate_limited

  Doorkeeper::AuthorizationsController.include(OauthRateLimits)
  Doorkeeper::AuthorizationsController.rate_limit_oauth :new, :create, :destroy,
    to: 30, name: "authorize", with: :oauth_authorization_rate_limited
end
