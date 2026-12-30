# Reads the 3D printing settings registered in
# config/initializers/print_queue.rb. A setting that doesn't parse falls
# back to its default, and one naming a team that's gone lets nobody in.
module PrintQueue
  module Config
    NOTICES = %w[each daily weekly off].freeze
    NOTICE_CHOICES = [ [ "An email each time", "each" ], [ "In the daily digest", "daily" ],
      [ "In the Weekly Infodump", "weekly" ], [ "Off", "off" ] ].freeze
    DEFAULT_NOTICES = "daily"
    DEFAULT_KEEP_FILES_MONTHS = "12"
    # The section's key where digests are registered (GatherPack::Digests).
    DIGEST_KEY = :print_queue

    module_function

    # The team whose members, and those of the teams below it, print. Nil
    # until one is chosen.
    def print_team
      Team.find_by(id: Settings[:prints_team].to_s.strip.presence)
    end

    # The teams whose members (and members of the teams below) can ask, or
    # nil when the setting is blank (everyone signed in).
    def requester_teams
      ids = Settings[:prints_requesters].to_s.split(/[\s,]+/).compact_blank
      ids.empty? ? nil : Team.where(id: ids).to_a
    end

    # The site's prints_notices: :each, :daily, :weekly or :off.
    def notices
      value = Settings[:prints_notices].to_s.strip.downcase
      (NOTICES.include?(value) ? value : DEFAULT_NOTICES).to_sym
    end

    # How the person hears about 3D prints: their own choice where Summaries
    # offers one, else the site's.
    def delivery_for(person)
      if defined?(GatherPack::Digests) && GatherPack::Digests.respond_to?(:delivery_for)
        value = GatherPack::Digests.delivery_for(DIGEST_KEY, person).to_s
        return :daily if value == "both"
        return value.to_sym if NOTICES.include?(value)
      end
      notices
    end

    # Months to keep a finished request's files; nil to keep them. Anything
    # that isn't a whole number above zero keeps them too.
    def keep_files_months
      value = Settings[:prints_keep_files_months].to_s.strip
      value.to_i if value.match?(/\A\d{1,4}\z/) && value.to_i.positive?
    end

    # [name, id] for each team, for the settings' pickers.
    def team_choices
      Team.order(:name).pluck(:name, :id)
    end
  end
end
