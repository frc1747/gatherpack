# Input the app can't read gets a refusal, or has the bad part left out,
# rather than a server error:
#
# - a tampered signed id (an Active Storage blob, say) goes back with a message;
# - NUL bytes are dropped from every param, as Postgres text can't hold them
#   (NullByteParams does the same for the request's own parameter hashes);
# - list searches (params[:q]) lose the parts Ransack can't build from, and a
#   search it still can't read goes back to the list without it. A search
#   sent as a list becomes an empty one; one sent as text is left as it is,
#   as Ransack ignores it and some controllers read q as typed text;
# - a controller that indexes into a search names it (`hash_params :q`), and
#   text sent in it becomes an empty search too;
# - a controller that reads q only as text names it (`text_params :q`), and
#   a hash or list sent in it is dropped.
module UnreadableInput
  extend ActiveSupport::Concern

  # The request's parsed parameters, as Rack and Rails each cache them. Body
  # params NullByteParams didn't read (multipart, or a form with no length)
  # are first parsed here, and Warden and Devise read these copies, not the
  # controller's params.
  REQUEST_PARAMETER_CACHES = %w[
    rack.request.form_hash rack.request.query_hash
    action_dispatch.request.request_parameters action_dispatch.request.query_parameters
    action_dispatch.request.parameters
  ].freeze

  # The params lists build their Ransack searches from.
  SEARCH_PARAMS = %w[q people_q].freeze

  GROUPING_KEYS = %w[g groupings c conditions].freeze
  SORT_KEYS = %w[s sorts].freeze
  ID_PREDICATE = /(?:\A|_)id_(?:not_)?(?:eq|in)\z/
  # Every id column a list can filter on is a uuid.
  UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/

  # Stands in for an id filter's value that is no id, so the filter still
  # matches nothing rather than being dropped and matching everything.
  NO_ID = "00000000-0000-0000-0000-000000000000"

  included do
    class_attribute :text_param_names, instance_writer: false, default: [].freeze
    class_attribute :hash_param_names, instance_writer: false, default: [].freeze

    # First, before anything (Warden, through current_user) reads the params.
    prepend_before_action :strip_null_bytes
    before_action :drop_unreadable_search_params

    rescue_from ActiveSupport::MessageVerifier::InvalidSignature, with: :unreadable_request
    rescue_from Ransack::InvalidSearchError, with: :unreadable_search
  end

  class_methods do
    def hash_params(*names)
      self.hash_param_names = (hash_param_names | names.map(&:to_s)).freeze
    end

    def text_params(*names)
      names = names.map(&:to_s)
      self.text_param_names = (text_param_names | names).freeze
      before_action do
        names.each { |name| params.delete(name) if params.key?(name) && !params[name].is_a?(String) }
      end
    end
  end

  private

  def strip_null_bytes
    without_null_bytes(params)
    REQUEST_PARAMETER_CACHES.each { |key| NullByteParams.strip(request.get_header(key)) }
  end

  def without_null_bytes(value)
    case value
    when String
      value.include?("\u0000") ? value.delete("\u0000") : value
    when Array
      value.map { |item| without_null_bytes(item) }
    when ActionController::Parameters, Hash
      value.each_pair { |key, item| value[key] = without_null_bytes(item) }
      value
    else
      value
    end
  end

  def drop_unreadable_search_params
    (SEARCH_PARAMS - text_param_names).each do |name|
      next unless params.key?(name)

      search = params[name]
      unless search.is_a?(ActionController::Parameters)
        params[name] = ActionController::Parameters.new unless search.is_a?(String) && !hash_param_names.include?(name)
        next
      end

      GROUPING_KEYS.each { |key| search.delete(key) if search.key?(key) && !search_nodes?(search[key]) }
      SORT_KEYS.each { |key| search.delete(key) if search.key?(key) && !search_sorts?(search[key]) }
      search.keys.grep(ID_PREDICATE).each { |key| readable_id_filter(search, key) }
    end
  end

  # Groupings and conditions are a list of hashes, or a hash of them by index.
  def search_nodes?(value)
    nodes = value.is_a?(Array) ? value : (value.values if value.is_a?(ActionController::Parameters))
    nodes&.all? { |node| node.is_a?(ActionController::Parameters) } || false
  end

  def search_sorts?(value)
    value.is_a?(String) || (value.is_a?(Array) && value.all?(String))
  end

  # An id filter's values must be uuids. Exclusions that can't be read are
  # dropped (they exclude nothing); matches that can't be read match nothing.
  def readable_id_filter(search, key)
    values = Array.wrap(search[key])
    return if values.all? { |value| readable_id?(value) }

    if key.include?("_not_")
      readable = values.select { |value| readable_id?(value) }
      key.end_with?("_in") && readable.any? ? search[key] = readable : search.delete(key)
    elsif key.end_with?("_in")
      search[key] = values.map { |value| readable_id?(value) ? value : NO_ID }
    else
      search[key] = NO_ID
    end
  end

  def readable_id?(value)
    value.is_a?(String) && (value.blank? || value.match?(UUID))
  end

  def unreadable_request
    if redirectable_request?
      status = request.get? || request.head? ? :found : :see_other
      redirect_to safe_back_location, alert: "That request couldn't be read.", status: status
    else
      head :unprocessable_entity
    end
  end

  # A GET goes to the same list without the search, a different URL, so it
  # can't come back here.
  def unreadable_search
    if !redirectable_request?
      head :unprocessable_entity
    elsif request.get? || request.head?
      path = ActionDispatch::Journey::Router::Utils.normalize_path(request.path)
      query = request.query_parameters.except(*SEARCH_PARAMS)
      redirect_to [ path, query.to_query.presence ].compact.join("?"), alert: "That search couldn't be read."
    else
      redirect_to safe_back_location, alert: "That search couldn't be read.", status: :see_other
    end
  end

  # A page or a Turbo form submission, which follows a redirect. Anything
  # else (JSON, a client preferring it, a script) gets a bare 422.
  def redirectable_request?
    format = request.format
    (format.html? || format.turbo_stream?) && !(request.xhr? && request.accepts.first&.json?)
  end
end
