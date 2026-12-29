# 3D print notices: the summary section, and the timeline entries that send
# them (see PrintQueue::EventNotices).
Rails.application.config.to_prepare do
  # The section of the daily email and the Weekly Infodump, and what lets
  # each person choose for themselves. Where this seam isn't merged, or
  # Summaries is off, PrintQueue::DigestJob sends the summary.
  if defined?(GatherPack::Digests)
    GatherPack::Digests.register(PrintQueue::Config::DIGEST_KEY, label: PrintQueue::SECTION,
      delivery: -> { PrintQueue::Config.notices },
      build: ->(person, since:) { PrintQueue::Digest.section(person, since: since) })
  end
end

# Subscribed once, outside to_prepare, so a development reload doesn't add
# another subscriber. The block finds the class when it runs.
ActiveSupport::Notifications.subscribe("print_request_event.gatherpack") do |*, payload|
  PrintQueue::EventNotices.handle(payload[:event])
end
