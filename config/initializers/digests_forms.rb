# Forms in the Weekly Infodump's "To do": every open form the reader or a
# ward still owes, under whoever has to act now (FormNextStep). Skipped while
# Forms is off.
Rails.application.config.to_prepare do
  if defined?(GatherPack::Digests)
    GatherPack::Digests.register_to_do(:forms, label: FormNextStep::KIND, order: 10,
      build: ->(reader) { FormNextStep.to_dos(reader) })
  end
end
