# Controllers whose q isn't simply handed to Ransack (see UnreadableInput).
Rails.application.config.to_prepare do
  # The search box reads q as one line of text: a hash or list there can't
  # be matched and only raised.
  SearchController.text_params :q

  # These index into q (q[:closed_eq], q[:name_i_cont], and q's
  # time_clock_period_id_eq for the hours a person sees), so text sent in it
  # becomes an empty search.
  QuestionsController.hash_params :q
  CalendarController.hash_params :q
  TimeClockPunchesController.hash_params :q
end
