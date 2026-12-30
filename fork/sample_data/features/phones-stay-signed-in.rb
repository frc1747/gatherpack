# Sample data for feature/phones-stay-signed-in
# (fork/sample_data/features/phones-stay-signed-in.rb).
#
# Keeps phones signed in for 30 days without use. No phone is loaded: a
# phone's sign-in only comes from signing in on one.
Hbr::SampleData.feature "feature/phones-stay-signed-in" do |s|
  s.setting :phone_sign_in_days, 30

  s.report "phones stay signed in for 30 days without use"
  s.expect("phones stay signed in") { PhoneSignIn.enabled? }
end
