# Adds Clock in to My GatherPack's phone tab bar, after Home, for people who
# are offered a clock-in code. Prepended where that feature is in the build
# (config/initializers/phone_clock_in.rb).
module PhoneClockInTab
  def my_gatherpack_phone_tabs
    tabs = super
    return tabs unless PhoneClockInCode.offered_to?(current_user.person)

    tab = MyGatherpackHelper::PhoneTab.new(label: "Clock in", path: phone_clock_in_code_path, icon: "qrcode")
    tabs.insert([ tabs.index { |other| other.path == root_path }.to_i + 1, tabs.size ].min, tab)
  end
end
