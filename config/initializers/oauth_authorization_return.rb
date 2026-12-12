Rails.application.config.to_prepare do
  # Prepended once per class: a second run without a class reload would move it
  # ahead of the rate limit (see oauth_rate_limits.rb).
  unless Doorkeeper::AuthorizationsController < OauthAuthorizationReturn::StoreSignedOutRequest
    Doorkeeper::AuthorizationsController.include(OauthAuthorizationReturn::StoreSignedOutRequest)
    Doorkeeper::AuthorizationsController.prepend_before_action :store_oauth_authorization_return, only: :new
  end

  Devise::SessionsController.include(OauthAuthorizationReturn::ReturnAfterSignOut)
end
