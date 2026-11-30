# The search box sends one line of text in q; a hash or list there can't be
# matched and only raised.
Rails.application.config.to_prepare do
  SearchController.text_params :q
end
