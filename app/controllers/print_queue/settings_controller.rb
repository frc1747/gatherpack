module PrintQueue
  # 3D Printing setup: who prints, who can ask, how people hear, and how
  # long files are kept.
  class SettingsController < BaseController
    KEYS = %i[prints_team prints_requesters prints_notices prints_keep_files_months].freeze

    # GET /print_queue/settings
    def show
      authorize :print_settings
      @values = KEYS.index_with { |key| Settings[key].to_s }
      @errors = []
    end

    # PATCH/PUT /print_queue/settings
    def update
      authorize :print_settings
      @values = KEYS.index_with { |key| posted(key) }
      @errors = errors_in(@values)
      return render :show, status: :unprocessable_content if @errors.any?

      @values.each { |key, value| Settings[key] = value unless value == Settings[key].to_s }
      redirect_to print_queue_settings_path, notice: "3D Printing setup was saved.", status: :see_other
    end

    private

    # What the form sent for a setting, as the text it's stored as. One that
    # wasn't on the form keeps its value.
    def posted(key)
      saved = Settings[key].to_s
      settings = params[:settings]
      return saved unless settings.respond_to?(:key?) && settings.key?(key)

      input = SettingInput.for(key)
      input ? input.text_from(settings[key], saved) : settings[key].to_s.strip
    end

    # Only a changed value is checked, so a team that has since gone doesn't
    # stop the rest from being saved.
    def errors_in(values)
      changed = values.reject { |key, value| value == Settings[key].to_s }
      messages = []
      messages << "Who prints: choose a team from the list." if changed[:prints_team].present? && !Team.exists?(id: changed[:prints_team])
      if changed.key?(:prints_requesters)
        added = changed[:prints_requesters].split - Settings[:prints_requesters].to_s.split
        messages << "Who can ask: choose teams from the list." if Team.where(id: added).count < added.size
      end
      messages << "3D print notices: choose one of the options." if changed.key?(:prints_notices) && !changed[:prints_notices].in?(PrintQueue::Config::NOTICES)
      if changed[:prints_keep_files_months].present? && !changed[:prints_keep_files_months].match?(/\A(?=.*[1-9])\d{1,4}\z/)
        messages << "Keep files for: use a whole number of months, or leave it blank to keep them."
      end
      messages
    end
  end
end
