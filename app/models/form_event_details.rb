# What an event question shows of its calendar event: name, when, and where.
# It's read from the event while the form is filled in, and kept with each
# submission as words, so a signed copy still says what was signed after the
# event moves or is deleted.
class FormEventDetails
  # Changing any of these on the event changes what respondents read.
  # time_kind exists only where events can be all day or to be announced.
  EVENT_ATTRIBUTES = %w[ name start_time end_time location time_kind ].freeze

  attr_reader :name, :time, :location

  def self.for(event)
    new(name: event.name, time: time_text(event), location: event.location) if event
  end

  def self.from_snapshot(snapshot)
    new(name: snapshot["name"], time: snapshot["time"], location: snapshot["location"]) if snapshot.present?
  end

  # In the site's time zone, as pages show it, wherever this runs.
  def self.time_text(event)
    helpers = ApplicationController.helpers
    Time.use_zone(Settings[:time_zone].presence || "UTC") do
      next helpers.event_time_text(event, date: true) if helpers.respond_to?(:event_time_text)

      [ event.start_time, event.end_time ].compact.map { |time| helpers.nice_datetime(time.in_time_zone) }.join(" – ")
    end
  end

  def initialize(name:, time:, location:)
    @name = name
    @time = time
    @location = location.presence
  end

  def summary
    [ time, location ].compact.join(" · ")
  end

  def snapshot
    { "name" => name, "time" => time, "location" => location }.compact
  end
end
