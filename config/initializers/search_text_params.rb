# These read q as one line of text, not as a list search: a hash or list
# there can't be matched and only raised.
Rails.application.config.to_prepare do
  SearchController.text_params :q
  SignupsController.text_params :q if defined?(SignupsController)
end
