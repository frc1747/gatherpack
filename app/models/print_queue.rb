# The 3D print queue: people ask for parts to be printed, the print team
# takes them, prints them and drops them off. This module holds what the
# rest of the feature shares; the rules are in
#
#   PrintQueue::Config      the settings, read
#   PrintQueue::Access      what one person may see and do
#   PrintQueue::Actions     every change to a request or a print
#   PrintQueue::WaitingOn   who is waiting on what
#   PrintQueue::Recipients  who hears about a change
#
# On screen a PrintJob is "a print".
#
# Notifications:
#
#   print_request_event.gatherpack  event: the PrintRequestEvent, after the
#                                   change it describes is committed
module PrintQueue
  # The menu, Setup and settings heading.
  SECTION = "3D Printing".freeze

  HOOK_TARGETS = %w[print_requests print_jobs printers].freeze
  # The hook each timeline entry runs: for its request, or for each of its
  # prints.
  REQUEST_HOOKS = {
    "submitted" => "print_requests - submitted",
    "done" => "print_requests - done",
    "declined" => "print_requests - declined"
  }.freeze
  PRINT_HOOKS = {
    "taken" => "print_jobs - taken",
    "dropped_off" => "print_jobs - ready",
    "problem" => "print_jobs - problem"
  }.freeze
  HOOK_EVENTS = (REQUEST_HOOKS.values + PRINT_HOOKS.values).freeze

  # An action that isn't allowed in the request's current state, or by this
  # person. The message is fit to show.
  class Refused < StandardError; end

  def self.enabled?
    GatherPack::Features.enabled?(:print_queue)
  end

  # Dates go by the site's time zone everywhere. A page is already in it, but
  # jobs and connected apps run in UTC, so don't use Date.current or a bare
  # to_date in the print queue.
  def self.today
    local(Time.current).to_date
  end

  # A time in the site's time zone.
  def self.local(time)
    time.in_time_zone(Time.find_zone(Settings[:time_zone].presence) || "UTC")
  end

  # ", due by Thu Jan 1, ASAP", to go on the end of a sentence's words about
  # it in a notice or summary.
  def self.due_text(print_request)
    date = print_request.needed_by
    "#{", due by #{date.strftime("%a %b %-d")}" if date}#{", ASAP" if print_request.asap?}"
  end

  # Whether url is an http or https link with a host, so it's safe to show
  # as one.
  def self.web_link?(url)
    uri = URI.parse(url.to_s.strip)
    uri.scheme&.downcase.in?(%w[http https]) && uri.host.present?
  rescue URI::InvalidURIError
    false
  end

  def self.event_logged(event)
    ActiveSupport::Notifications.instrument("print_request_event.gatherpack", event: event)
    run_hooks(REQUEST_HOOKS[event.action], [ event.print_request ])
    run_hooks(PRINT_HOOKS[event.action], event.prints) if PRINT_HOOKS.key?(event.action)
  end

  def self.run_hooks(name, records)
    return if name.nil?

    Hook.where(event: name).each { |hook| records.each { |record| hook.run(record) } }
  end
end
