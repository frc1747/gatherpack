# Drops NUL bytes from the request's query and form parameters before anything
# reads them: Postgres text can't hold one, so a single "%00" in a sign-in
# email was a server error. Rack and Rails each parse and cache their own copy
# (Warden reads Rack's, controllers read Rails'), so both are parsed here and
# cleaned in place. A body that doesn't parse is left for Rails to refuse as
# it would anyway. UnreadableInput strips the controller's params as well,
# which covers path parameters.
class NullByteParams
  NUL = "\u0000"

  def initialize(app)
    @app = app
  end

  def call(env)
    strip_parameters(env)
    @app.call(env)
  end

  private

  def strip_parameters(env)
    rack_request = Rack::Request.new(env)
    request = ActionDispatch::Request.new(env)
    [ -> { rack_request.GET }, -> { rack_request.POST }, -> { request.GET }, -> { request.POST } ].each do |parsed|
      strip(parsed.call)
    rescue StandardError
      next
    end
  end

  def strip(value)
    case value
    when String
      value.include?(NUL) ? value.delete(NUL) : value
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
