# Throttles the OAuth endpoints per client IP, so client secrets, authorization
# codes and tokens can't be guessed at speed from one address. Counts are kept
# where AuthenticationRateLimits keeps them. See
# config/initializers/doorkeeper_rate_limits.rb.
module OauthRateLimits
  extend ActiveSupport::Concern

  MESSAGE = "Too many requests. Wait a minute and try again.".freeze

  # What Doorkeeper's error page reads.
  ErrorPage = Struct.new(:body)

  class_methods do
    # The actions share one count. It is checked before the controller's other
    # callbacks, so requests Doorkeeper turns away are counted too.
    def rate_limit_oauth(*actions, to:, name:, with:)
      rate_limit to: to, within: 1.minute, only: actions, name: name, with: with,
        store: AuthenticationRateLimits, prepend: true
    end
  end

  private

  # For the endpoints clients call directly: an OAuth error response.
  def oauth_request_rate_limited
    set_oauth_rate_limit_headers
    render json: oauth_rate_limit_error, status: :too_many_requests
  end

  # For the authorization endpoint, which people visit: Doorkeeper's error page.
  # It never redirects, as nothing about the request has been checked yet.
  def oauth_authorization_rate_limited
    set_oauth_rate_limit_headers
    render :error, locals: { error_response: ErrorPage.new(oauth_rate_limit_error) }, status: :too_many_requests
  end

  def set_oauth_rate_limit_headers
    response.headers["Cache-Control"] = "no-store"
    response.headers["Retry-After"] = 1.minute.to_i.to_s
  end

  def oauth_rate_limit_error
    { error: "temporarily_unavailable", error_description: MESSAGE }
  end
end
