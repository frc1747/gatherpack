# Sample data for feature/phone-clock-in (fork/sample_data/features/phone-clock-in.rb).
#
# Turns the feature on. Ella Brown (member@example.com) can open Clock-in code
# and scan it at the kiosk: the season's time period covers everyone. No code is
# loaded, since one lasts a minute and works once. The two kiosk settings stay
# at their defaults, so cards keep working.
Hbr::SampleData.feature "feature/phone-clock-in" do |s|
  s.enable_feature :phone_clock_in

  s.report "phone clock-in on: sign in as member@example.com and open Clock-in code"
  s.expect("Ella is offered a clock-in code") { PhoneClockInCode.offered_to?(User.find_by!(email: "member@example.com").person) }
end
