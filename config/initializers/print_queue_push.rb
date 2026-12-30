# Phone notifications for 3D prints, on top of the emails PrintNotices sends.
# The topic is offered only while the print queue is on; nothing is pushed
# while it or phone notifications are off.
Rails.application.config.to_prepare do
  PrintNotices.prepend(PrintQueuePushConnector)

  GatherPack::PushTopics.register(:print_queue, label: "3D prints", hint: "When a print is ready, or a request needs you or changes", default_on: false,
    available: -> { GatherPack::Features.enabled?(:print_queue) })
end
