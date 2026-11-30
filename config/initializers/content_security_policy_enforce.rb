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

# One nonce for the whole session, not one per response. Turbo keeps the
# document it loaded first and the browser holds it to that response's nonce,
# so a page reached by a Turbo visit must use the same one for its inline
# scripts to run. Signing in or out starts over with a new one. A request with
# no session to keep it in (get_page's render) gets one of its own.
Rails.application.config.content_security_policy_nonce_generator = lambda do |request|
  session = request.session
  next SecureRandom.base64(16) if session.respond_to?(:enabled?) && !session.enabled?

  session[:csp_nonce] = SecureRandom.base64(16) if session[:csp_nonce].blank?
  session[:csp_nonce]
end

# Devise keeps the session's contents when it signs someone in; signing out
# clears them.
Warden::Manager.after_set_user except: :fetch do |_user, warden, _options|
  warden.request.session.delete(:csp_nonce)
end
