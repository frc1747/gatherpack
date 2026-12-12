# Sign-ups in the Weekly Infodump's "To do" (GatherPack::Digests): each
# person's upcoming places, and the sheets their organizers want mentioned
# while they still need people (SignupsToDo). Skipped while Sign-up Sheets
# are off.
Rails.application.config.to_prepare do
  GatherPack::Digests.register_to_do(:signups, label: SignupsToDo::KIND, order: 20,
    build: ->(reader) { SignupsToDo.new(reader).items })

  # The sheet's opt-in, saved without editing the controller. Prepending
  # twice after a reload does nothing.
  SignupSheetsController.prepend(SignupSheetInfodumpParams)
end
