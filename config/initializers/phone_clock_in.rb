# Phone clock-in: a signed-in person's phone shows a QR code that the time
# kiosk's scanner reads in place of their card (see PhoneClockInCode). Cards
# keep working unless one of the two settings below says otherwise. Off by
# default.
Rails.application.routes.append do
  resource :phone_clock_in_code, only: %i[ show create ], path: "clock_in_code" do
    get :scanned
  end
end

Rails.application.config.to_prepare do
  # Offered only to people with something to clock in to, where nav items can
  # say who they're for (feature/nav-item-visible); without that, to everyone.
  nav_visibility = GatherPack::Feature::NavItem.members.include?(:visible) ? { visible: ->(user) { PhoneClockInCode.offered_to?(user.person) } } : {}

  GatherPack::Features.register(
    GatherPack::Feature.new(
      key: :phone_clock_in,
      label: "Phone Clock-in",
      description: "People clock in at the time kiosk with a changing code on their phone, as well as with a card",
      default_enabled: false,
      nav_section: "Time",
      nav_items: [ GatherPack::Feature::NavItem.new(label: "Clock-in code", path: :phone_clock_in_code_path, icon: "qrcode", **nav_visibility) ]
    )
  )

  Settings.register(:time_kiosk_managers_need_phone_code, :boolean, "Kiosk: Manager Button Needs a Phone Code", "false", "Time Clock",
    "With Phone Clock-in on, the kiosk's Manager button (clocking other people out) works only after scanning the code on a manager's phone. Their card still clocks them in and out.")
  Settings.register(:time_kiosk_phone_only_team, :phone_code_team, "Kiosk: Who Must Use Their Phone", "", "Time Clock",
    "With Phone Clock-in on, cards stop working for members of this team and the teams under it. Anyone without a login keeps using their card.")

  if defined?(MyGatherpack::Menu)
    MyGatherpack::Menu.table = MyGatherpack::Menu.table.merge(phone_clock_in_code_path: { top: 5 })
    MyGatherpackHelper.prepend(PhoneClockInTab)
  end

  if defined?(GatherPack::PersonMerge)
    GatherPack::PersonMerge.register :phone_clock_in_codes, :person_id, action: :delete, label: "Phone clock-in codes"
  end
end
