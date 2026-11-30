# Sends the content security policy as Content-Security-Policy when the
# csp_enforce setting is on, and as Content-Security-Policy-Report-Only when
# it's off. Read on every request, so a change applies without a restart.
#
# It sits just inside ActionDispatch::ContentSecurityPolicy::Middleware, which
# builds the header after the app returns, so every response that gets the
# policy follows the setting, including ones a controller callback halts
# early. A controller's own content_security_policy_report_only runs later
# and still wins.
class ContentSecurityPolicyEnforce
  def initialize(app)
    @app = app
  end

  def call(env)
    env[ActionDispatch::ContentSecurityPolicy::Request::POLICY_REPORT_ONLY] = !Settings[:csp_enforce]
    @app.call(env)
  end
end

Rails.application.config.middleware.insert_after ActionDispatch::ContentSecurityPolicy::Middleware, ContentSecurityPolicyEnforce

# One nonce for the whole session, not one per response, replacing the
# generator in content_security_policy.rb. Turbo keeps the document it loaded
# first and the browser holds it to that response's nonce, so a page reached by
# a Turbo visit must use the same one for its inline scripts to run (the Rails
# security guide suggests a session-based nonce for this reason).
#
# It's kept at sign-in, since a Turbo form that signs someone in (sign-up,
# password reset) stays in the document it started in, and it's carried over
# when signing out (or a timeout) clears the session, since the sign-in page
# that follows is a Turbo visit too. Only a page that puts it in its HTML
# stores it, so a response that can't carry the page's scripts (JSON, the
# health check, a webhook) never starts or loads a session; such a response,
# and one with no session at all (get_page's render), gets a nonce of its own.
module ContentSecurityPolicySessionNonce
  SESSION_KEY = :csp_nonce
  # Holds the nonce while signing out clears the session.
  SIGNED_OUT_NONCE = "content_security_policy.signed_out_nonce"

  def self.call(request)
    stored(request) || carried_over(request) || SecureRandom.base64(16).tap do |nonce|
      request.session[SESSION_KEY] = nonce if rendering_html?(request)
    end
  end

  # Without loading a session unless a page is rendering and the request brought
  # the session cookie, as loading one sends a cookie back.
  def self.stored(request)
    return unless session_enabled?(request)

    session = request.session
    return unless session.loaded? || (rendering_html?(request) && request.cookies.key?(session_cookie))

    session[SESSION_KEY].presence
  end

  # The nonce of a session that signing out cleared during this request.
  def self.carried_over(request)
    nonce = request.get_header(SIGNED_OUT_NONCE)
    request.session[SESSION_KEY] = nonce if nonce
  end

  # A view asking for the nonce while it renders an HTML page. The policy header
  # asks too, but only once the controller has finished.
  def self.rendering_html?(request)
    controller = request.controller_instance
    session_enabled?(request) && controller.is_a?(ActionController::Base) && !controller.performed? &&
      request.format.html?
  end

  def self.session_enabled?(request)
    session = request.session
    !session.respond_to?(:enabled?) || session.enabled?
  end

  def self.session_cookie
    Rails.application.config.session_options[:key]
  end
end

Rails.application.config.content_security_policy_nonce_generator = ContentSecurityPolicySessionNonce

Warden::Manager.before_logout do |_user, warden, _options|
  nonce = warden.request.session[ContentSecurityPolicySessionNonce::SESSION_KEY]
  warden.env[ContentSecurityPolicySessionNonce::SIGNED_OUT_NONCE] ||= nonce if nonce
end
