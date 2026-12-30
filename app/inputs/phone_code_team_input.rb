# The team picker for the kiosk_phone_only_team setting, where blank means
# cards work for everyone.
class PhoneCodeTeamInput < TeamSelectInput
  def input(wrapper_options = nil)
    options[:collection] ||= [ [ "Nobody: cards work for everyone", "" ] ] + Team.order(:name).pluck(:name, :id)
    super
  end
end
