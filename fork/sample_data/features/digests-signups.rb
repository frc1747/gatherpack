# Sign-ups in the Weekly Infodump's "To do". Lunch Sign-ups asks to be
# mentioned while places are open (More choices on its edit page), so people
# it's open to whose family has no place at the Harvest Lunch see "Lunch
# Sign-ups still needs: ..." under You. Paula brings dessert for Grace (put
# down by the sheet's organizer, Chloe), so Paula's To do lists "Dessert ×1,
# Lunch Sign-ups, for Grace, due <date>" under You, and not again under
# Grace. Turn on Summaries (feature_digests) to see it; with no email
# gateway the infodump is only logged.
Hbr::SampleData.feature "feature/digests-signups" do |s|
  lunch = SignupSheet.find_by!(title: "Lunch Sign-ups")
  lunch.update!(mention_in_infodump: true) unless lunch.mention_in_infodump?

  harvest = Event.find_by!(name: "Harvest Lunch")
  desserts = lunch.signup_positions.find_by!(name: "Dessert")
  slot = desserts.signup_slots.find_by!(event: harvest)
  paula = Person.find_by(first_name: "Paula", last_name: "Miller")
  grace = s.person("Grace")
  # Paula is Grace's parent when the person fields data is in the build.
  # She isn't on a Northwind team, so she isn't in the sheet's audience: its
  # organizer (Chloe) puts her down, as the sign-up credit data does.
  family = paula && Relationship.exists?(parent: paula, child: grace)
  if family
    Signup.find_by(signup_slot: slot, person: paula) ||
      Signup.place!(slot: slot, person: paula, signed_up_by: s.person("Chloe"), on_behalf_of: grace, quantity: 1)
  end

  # What To do lists, as SignupsToDo decides it.
  lines = ->(person) { SignupsToDo.new(person).items.map { |item| item.text.to_s } }
  still_needs = "<strong>Lunch Sign-ups</strong> still needs:"

  s.report "Lunch Sign-ups is mentioned in the Weekly Infodump"
  s.expect("Lunch Sign-ups asks to be mentioned") { lunch.reload.mention_in_infodump? }
  # Ben is in the sheet's audience, with no family and no place at the Harvest Lunch.
  s.expect("Ben's To do says Lunch Sign-ups still needs people") { lines.(s.person("Ben")).any? { |text| text.start_with?(still_needs) } }
  if family
    s.expect("Paula brings dessert for Grace") do
      Signup.active.exists?(signup_slot: slot, person: paula, on_behalf_of: grace)
    end
    s.expect("Paula's To do lists the dessert, for Grace") { lines.(paula).include?("<strong>Dessert</strong> ×1, Lunch Sign-ups, for Grace") }
    s.expect("Grace's To do doesn't ask her to sign up, as Paula has") { lines.(grace).none? { |text| text.start_with?(still_needs) } }
  end
end
