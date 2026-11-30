# Sends the content security policy as Content-Security-Policy when the
# csp_enforce setting is on, and as Content-Security-Policy-Report-Only when
# it's off. Read on every request, so a change applies without a restart.
# Responses Rails sends without a controller keep the configured report-only
# header.
module ContentSecurityPolicyEnforcement
  extend ActiveSupport::Concern

  included do
    # First, so redirects from later callbacks follow the setting too.
    prepend_before_action :apply_content_security_policy_setting
  end

  private

  def apply_content_security_policy_setting
    request.content_security_policy_report_only = !Settings[:csp_enforce]
  end
end
