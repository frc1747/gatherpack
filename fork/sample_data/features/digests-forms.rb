# Forms in the Weekly Infodump's "To do". Paula has two children with forms
# owed: Kate's Parent Consent waits for Paula's signature (from the forms
# layer), and Grace hasn't filled in Summer Session Interest, a form with no
# deadline that asks only her. Paula's To do lists "Sign Parent Consent for
# Kate" under You, and "Fill in Summer Session Interest, no deadline" under
# Grace. Turn on Summaries (feature_digests) to see it; with no email
# gateway the infodump is only logged.
Hbr::SampleData.feature "feature/digests-forms" do |s|
  admin = s.login(:admin)
  paula = s.login(:parent1)
  grace = s.person("Grace")
  kate = s.person("Kate")

  interest = s.upsert!(Form, { key: "summer_session_interest" },
    title: "Summer Session Interest", team: s.team(:youth), status: "open", created_by: admin,
    description: "Tell us whether you'd like a place in the summer session.",
    opens_at: s.clock.days_ago(5), closes_at: nil)
  FormAudienceRule.find_or_create_by!(form: interest, effect: "include", target_type: "person", person: grace)
  s.upsert!(FormQuestion, { form: interest, key: "interested" },
    position: 0, kind: "input", label: "Would you like a place in the summer session?", data_type: "boolean")

  to_dos = FormNextStep.to_dos(paula)
  line = ->(person, text) { to_dos.any? { |item| item.person == person && item.text.to_s == text } }

  s.report "Paula's To do: sign Kate's Parent Consent; Grace fills in Summer Session Interest"
  s.expect("Paula signs Kate's Parent Consent") { line.call(paula, "Sign <strong>Parent Consent</strong> for Kate") }
  s.expect("Grace fills in Summer Session Interest") { line.call(grace, "Fill in <strong>Summer Session Interest</strong>") }
  s.expect("Summer Session Interest has no deadline") { to_dos.find { |item| item.person == grace && item.text.to_s.include?("Summer Session") }&.due.nil? }
  s.expect("Kate's Parent Consent isn't listed under Kate") { to_dos.none? { |item| item.person == kate && item.text.to_s.include?("Parent Consent") } }
end
