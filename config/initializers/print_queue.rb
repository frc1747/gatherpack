# The 3D print queue: the feature switch, settings, menu section, managed
# lists and hook events. Uses config.to_prepare (like features.rb) so the
# registrations are replayed after each development reload.
Rails.application.config.to_prepare do
  section = PrintQueue::SECTION

  # Each page is refused to people it isn't for, so its menu item is hidden
  # from them where menu items take a visible check. Until a print team is
  # chosen that leaves admins.
  requests_visible = {}
  prints_visible = {}
  printers_visible = {}
  if GatherPack::Feature::NavItem.members.include?(:visible)
    requests_visible[:visible] = ->(user) { PrintRequestPolicy.new(user, PrintRequest).index? }
    prints_visible[:visible] = ->(user) { PrintJobPolicy.new(user, PrintJob).index? }
    printers_visible[:visible] = ->(user) { PrinterPolicy.new(user, Printer).index? }
  end

  GatherPack::Features.register_section(section, position: 36)

  GatherPack::Features.register(
    GatherPack::Feature.new(
      key: :print_queue,
      label: "3D Print Queue",
      description: "Members ask for parts to be 3D printed; the print team takes them, prints them and drops them off",
      default_enabled: false,
      nav_section: section,
      nav_position: 10,
      nav_items: [
        GatherPack::Feature::NavItem.new(label: "3D print requests", path: :print_queue_requests_path, icon: "cube", **requests_visible),
        GatherPack::Feature::NavItem.new(label: "To print", path: :print_queue_prints_path, icon: "layer-group", **prints_visible),
        GatherPack::Feature::NavItem.new(label: "Printers", path: :print_queue_printers_path, icon: "print", **printers_visible)
      ],
      setup_section: section,
      setup_items: [
        GatherPack::Feature::SetupItem.new(label: section, path: :print_queue_settings_path,
          policy_check: ->(view) { PrintSettingsPolicy.new(view.current_user, :print_settings).show? })
      ]
    )
  )

  # Teams are stored by id, so renaming one doesn't cut people off.
  Settings.register(:prints_team, :string, "Who Prints", "", section,
    "The print team: its members and those of the teams below it see the queue and take prints. " \
    "Put this team directly under your main team. Under another team, its members would also count as members of that one")
  Settings.register(:prints_requesters, :text, "Who Can Ask", "", section,
    "Teams whose members (and members of the teams below) can ask for 3D prints. Blank: everyone signed in, guardians too")
  Settings.register(:prints_notices, :string, "3D Print Notices", PrintQueue::Config::DEFAULT_NOTICES, section,
    "How people hear about 3D prints, unless they choose for themselves")
  Settings.register(:prints_keep_files_months, :string, "Keep Files For (months)", PrintQueue::Config::DEFAULT_KEEP_FILES_MONTHS, section,
    "Files of requests finished longer ago than this are deleted. The request and its timeline stay. Blank: keep them")

  if Settings.respond_to?(:input)
    Settings.input(:prints_team, :select, choices: -> { PrintQueue::Config.team_choices }, include_blank: true)
    Settings.input(:prints_requesters, :checkboxes, choices: -> { PrintQueue::Config.team_choices }, separator: "\n",
      default_label: "Everyone signed in")
    Settings.input(:prints_notices, :select, choices: PrintQueue::Config::NOTICE_CHOICES)
  end
  if Settings.respond_to?(:page)
    Settings.page(section, :print_queue_settings_path, label: "3D Printing setup", if: -> { PrintQueue.enabled? })
  end

  # The things a group names for its 3D printing (GatherPack::ManagedLists).
  if defined?(GatherPack::ManagedLists)
    GatherPack::ManagedLists.register(:print_materials, model: "PrintMaterial", label: "Material", plural_label: "Materials",
      setup_section: section, setup_position: 20, feature: :print_queue,
      description: "What parts can be printed in. People asking can also say \"Not sure\".")
    GatherPack::ManagedLists.register(:print_colors, model: "PrintColor", label: "Color", plural_label: "Colors",
      setup_section: section, setup_position: 21, feature: :print_queue,
      description: "The colors people can ask for. They can also say \"Any\".")
    GatherPack::ManagedLists.register(:print_strengths, model: "PrintStrength", label: "Strength", plural_label: "Strengths",
      setup_section: section, setup_position: 22, feature: :print_queue,
      description: "How strong a part should be, in plain words. The person printing sees the settings behind each one.",
      fields: [
        { name: :description, label: "Shown under it", hint: "What it's good for, for example \"Takes load or hits\"." },
        { name: :layer_height, label: "Layer height (mm)" },
        { name: :walls, label: "Walls" },
        { name: :infill_percent, label: "Infill (%)" }
      ])
    GatherPack::ManagedLists.register(:print_nozzle_types, model: "PrintNozzleType", label: "Nozzle Type", plural_label: "Nozzle Types",
      setup_section: section, setup_position: 23, feature: :print_queue,
      description: "What printers' nozzles are made of.")
    GatherPack::ManagedLists.register(:print_pickup_places, model: "PrintPickupPlace", label: "Pickup Place", plural_label: "Pickup Places",
      setup_section: section, setup_position: 24, feature: :print_queue,
      description: "Where finished prints are left. Use the group's own places, never someone's home address.",
      fields: [ { name: :handed_over, label: "Handed straight to them", hint: "The print counts as picked up, and no pickup notice is sent." } ])
  end

  # Leaving the print team puts unstarted prints back in the queue.
  Membership.include(PrintQueue::TeamChanges::OnMembership)
  Person.include(PrintQueue::TeamChanges::OnPerson)

  GatherPack::HookCatalog.register_targets(*PrintQueue::HOOK_TARGETS)
  GatherPack::HookCatalog.register_events(*PrintQueue::HOOK_EVENTS)
end
