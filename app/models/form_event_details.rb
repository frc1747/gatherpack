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

  # In the site's time zone, as pages show it, wherever this runs. An event
  # of whole days gives only its dates: "Fri, March 12 – Sun, March 14, 2027".
  def self.time_text(event)
    Time.use_zone(Settings[:time_zone].presence || "UTC") do
      first = event.start_time.in_time_zone
      last = event.end_time&.in_time_zone
      tba = event.try(:time_tba?)
      whole_days = tba || event.try(:all_day_span?)
      last -= 1 if whole_days && last && last > first && last == last.beginning_of_day
      last = nil if last && whole_days && last.to_date == first.to_date
      text = whole_days ? day_range(first, last) : time_range(first, last)
      tba ? "#{text}, time to be announced" : text
    end
  end

  def self.day_range(first, last)
    return first.strftime("%A, %B %-d, %Y") unless last

    "#{first.strftime(first.year == last.year ? "%a, %B %-d" : "%a, %B %-d, %Y")} – #{last.strftime("%a, %B %-d, %Y")}"
  end

  def self.time_range(first, last)
    clock = "%-I:%M %p"
    return first.strftime("%A, %B %-d, %Y, #{clock}") unless last
    return "#{first.strftime("%A, %B %-d, %Y, #{clock}")} – #{last.strftime(clock)}" if first.to_date == last.to_date

    "#{first.strftime("%a, %B %-d, #{clock}")} – #{last.strftime("%a, %B %-d, %Y, #{clock}")}"
  end
  private_class_method :day_range, :time_range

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
