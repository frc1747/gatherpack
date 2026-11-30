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
