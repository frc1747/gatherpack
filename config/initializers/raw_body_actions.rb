# Actions that read only the raw request body. UnreadableInput's param
# callbacks would parse it first, ahead of the action's own rate limit and
# size checks, so they are skipped there.
Rails.application.config.to_prepare do
  GatewaysController.skip_before_action :strip_null_bytes, :drop_unreadable_search_params, only: :webhook
end
