# The print queue's columns that point at a person, registered where people
# can be merged (GatherPack::PersonMerge); without it there's nothing to
# register. to_prepare runs after every initializer has loaded, so file
# order doesn't matter.
Rails.application.config.to_prepare do
  next unless defined?(GatherPack::PersonMerge)

  merge = GatherPack::PersonMerge

  merge.register :print_requests, :requested_by_id, label: "3D print requests"
  merge.register :print_request_followers, :person_id, unique_by: :print_request_id, model: PrintRequestFollower,
    label: "3D print requests followed"
  merge.register :print_files, :uploaded_by_id, label: "3D print files added"
  merge.register :print_jobs, :person_id, label: "3D prints taken"
  merge.register :printers, :owner_id, label: "3D printers"
  merge.register :print_request_events, :actor_id, label: "3D print request history"
  # The day the print queue's own summary last went out: the kept person's
  # stands.
  merge.register :print_summary_sends, :person_id, action: :delete, model: PrintSummarySend,
    label: "3D printing summary sends"
end
