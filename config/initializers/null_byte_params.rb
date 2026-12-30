# Drops NUL bytes from the query string and from form-encoded bodies before
# anything reads them: Postgres text can't hold one, so a single "%00" in a
# sign-in email was a server error. Rack and Rails each parse and cache their
# own copy (Warden reads Rack's, controllers read Rails'), so both are parsed
# here and cleaned in place.
#
# Other bodies (JSON, multipart, a body with no length) are never read here:
# they are left to the routed controller, its size limits and its own parser.
# Inbound email is left alone entirely, as its ingresses keep the message's
# raw bytes. UnreadableInput strips the controller's params as well, which
# covers path parameters and the other bodies.
class NullByteParams
  NUL = "\u0000".b
  FORM = "application/x-www-form-urlencoded"
  SKIPPED_PATHS = %r{\A/+rails/+action_mailbox/}

  def initialize(app)
    @app = app
  end

  def call(env)
    strip_parameters(env) unless SKIPPED_PATHS.match?(env["PATH_INFO"].to_s)
    @app.call(env)
  end

  private

  def strip_parameters(env)
    rack_request = Rack::Request.new(env)
    request = ActionDispatch::Request.new(env)
    parsers = [ -> { rack_request.GET }, -> { request.GET } ]
    parsers += [ -> { rack_request.POST }, -> { request.POST } ] if form_body?(rack_request)

    parsers.each do |parsed|
      self.class.strip(parsed.call)
    rescue StandardError
      # Rails refuses a body or query it can't parse later, as it would anyway.
      next
    end
  end

  def form_body?(rack_request)
    rack_request.media_type == FORM && rack_request.content_length.to_i.positive?
  end

  # Strips in place. Works on bytes, so a value that isn't valid UTF-8 is
  # cleaned too (a NUL byte is never part of a multibyte character).
  def self.strip(value)
    case value
    when String
      bytes = value.b
      bytes.include?(NUL) ? bytes.delete(NUL).force_encoding(value.encoding) : value
    when Array
      value.map! { |item| strip(item) }
    when Hash
      value.each_pair { |key, item| value[key] = strip(item) }
    else
      value
    end
  end
end

Rails.application.config.middleware.insert_before Warden::Manager, NullByteParams
