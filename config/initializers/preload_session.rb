# Keeps a preloaded page from undoing what the next request put in the session.
#
# Turbo loads a link's page when the mouse rests on it, and the session lives in
# a cookie that every signed-in response sends back. A preload that starts
# before a button is pressed and finishes after it would replace the button's
# cookie with its own older one, losing a message such as "Saved". So a preload
# sends no session cookie when all it has to add is the time of the request.
#
# Anything else it changed is saved as usual: a timeout's sign-out, a
# remembered sign-in, the page's script nonce, a message shown or added. So is
# the time once the saved one is REFRESH_AFTER old, because following a
# preloaded link makes no second request: without it, someone reading page after
# page would be signed out for being idle.
class PreloadSession
  REFRESH_AFTER = 5.minutes
  HEADERS = %w[X-Sec-Purpose Sec-Purpose].freeze
  LOGIN_SESSION = "warden.user.user.session"
  LAST_REQUEST = "last_request_at"

  def initialize(app)
    @app = app
  end

  def call(env)
    request = ActionDispatch::Request.new(env)
    return @app.call(env) unless preload?(request)

    before = request.session.to_hash.deep_dup
    @app.call(env).tap do
      request.session_options[:skip] = true if recent?(before) && same_but_for_time?(before, request.session.to_hash)
    end
  end

  private

  def preload?(request)
    request.get? && HEADERS.any? { |name| request.headers[name].to_s.start_with?("prefetch") }
  end

  def recent?(session)
    last_request = session.dig(LOGIN_SESSION, LAST_REQUEST)
    last_request.is_a?(Integer) && last_request > REFRESH_AFTER.ago.to_i
  end

  def same_but_for_time?(before, after)
    without_time(before) == without_time(after)
  end

  def without_time(session)
    session.merge(LOGIN_SESSION => session[LOGIN_SESSION]&.except(LAST_REQUEST))
  end
end

Rails.application.config.middleware.insert_before Warden::Manager, PreloadSession
