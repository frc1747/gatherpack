require "test_helper"
require_relative "../support/signups_world"

class SignupSheetTest < ActiveSupport::TestCase
  include SignupsWorld

  setup do
    build_signups_world
    @sheet = create_world_sheet
  end

  test "slots exist for every position at every event" do
    cashier = @sheet.signup_positions.create!(name: "Cashier", capacity: 2)
    second = create_world_event("Second Game", Time.zone.parse("2026-10-31 10:00"))
    @sheet.signup_sheet_events.create!(event: second)
    @sheet.signup_positions.create!(name: "Cook")

    assert_equal 4, @sheet.signup_slots.count
    assert_equal [ @event.id, second.id ].sort, cashier.signup_slots.pluck(:event_id).sort

    SignupSlot.where(signup_position: cashier, event: second).delete_all
    @sheet.sync_slots!
    assert_equal 4, @sheet.signup_slots.count
  end

  test "removing an event or position is refused while it has sign-ups that aren't cancelled" do
    cashier = @sheet.signup_positions.create!(name: "Cashier")
    signup = Signup.place!(slot: slot_for(cashier), person: person(:student), signed_up_by: person(:student))
    link = @sheet.signup_sheet_events.find_by!(event: @event)

    assert_not link.destroy
    assert_match "has sign-ups", link.errors.full_messages.to_sentence
    assert_not cashier.destroy
    assert_not @sheet.destroy
    assert_match "Archive it instead", @sheet.errors.full_messages.to_sentence

    signup.cancel!
    assert link.reload.destroy
    assert_equal 0, cashier.signup_slots.count
    assert_not Signup.exists?(signup.id)
  end

  test "an event with sign-ups can't be deleted until they're all cancelled" do
    cashier = @sheet.signup_positions.create!(name: "Cashier")
    first = Signup.place!(slot: slot_for(cashier), person: person(:student), signed_up_by: person(:student))
    second = Signup.place!(slot: slot_for(cashier), person: person(:student2), signed_up_by: person(:student2))
    second.fulfilled!

    assert_not @event.reload.destroy
    # EventsController#destroy uses destroy!.
    assert_raises(ActiveRecord::RecordNotDestroyed) { @event.reload.destroy! }
    assert Event.exists?(@event.id)

    first.cancel!
    assert_raises(ActiveRecord::RecordNotDestroyed) { @event.reload.destroy! }

    second.cancel!
    @event.reload.destroy!
    assert_not Event.exists?(@event.id)
    assert_equal 0, SignupSlot.where(event_id: @event.id).count
    assert_not Signup.exists?(first.id)
  end

  test "the audience with no rules is the sheet's team and every team below it" do
    assert @sheet.open_to?(person(:student))
    assert @sheet.open_to?(person(:worker))
    assert_not @sheet.open_to?(person(:parent))
    assert_not @sheet.open_to?(person(:outsider))
  end

  test "audience rules include and exclude teams, badges and people" do
    @sheet.signup_audience_rules.create!(effect: :include, target_type: :team, team: @students)
    @sheet.signup_audience_rules.create!(effect: :include, target_type: :person, person: person(:outsider), created_by: person(:admin))
    @sheet.signup_audience_rules.create!(effect: :include, target_type: :badge, badge: @license_badge, created_by: person(:admin))
    @sheet.signup_audience_rules.create!(effect: :exclude, target_type: :person, person: person(:student2))

    audience = @sheet.reload.audience
    assert_includes audience, person(:student)
    assert_includes audience, person(:outsider)
    assert_includes audience, person(:worker)
    assert_not_includes audience, person(:student2)
    assert_not_includes audience, person(:concessions_manager)
  end

  test "a team rule can leave out managers" do
    @sheet.signup_audience_rules.create!(effect: :include, target_type: :team, team: @concessions, include_managers: false)

    assert @sheet.reload.open_to?(person(:worker))
    assert_not @sheet.open_to?(person(:concessions_manager))
  end

  test "takers are the signer and the people they can sign up through the sheet's relationship types" do
    assert_equal [ person(:student) ], @sheet.takers_for(person(:student)).to_a
    assert_empty @sheet.takers_for(person(:parent))

    @sheet.update!(others_relationship_type_ids: [ @parent_of.id, "" ])
    assert_equal [ person(:student) ], @sheet.takers_for(person(:parent)).to_a, "a parent signs up their child"
    assert_equal [ person(:student) ], @sheet.takers_for(person(:student)).to_a, "a child doesn't sign up their parent"

    @sheet.update!(others_relationship_type_ids: [ @sibling_of.id ])
    assert_equal [ person(:student) ], @sheet.takers_for(person(:sibling)).to_a
    @sheet.signup_audience_rules.create!(effect: :include, target_type: :person, person: person(:sibling), created_by: person(:admin))
    @sheet.signup_audience_rules.create!(effect: :include, target_type: :team, team: @students)
    assert_includes @sheet.reload.takers_for(person(:student)), person(:sibling), "a type that reads the same both ways works both ways"
  end

  test "the mode follows the ticked relationships, and anyone is kept" do
    assert @sheet.on_behalf_of_nobody_else?

    @sheet.update!(others_relationship_type_ids: [ @parent_of.id ])
    assert @sheet.on_behalf_of_related_people?

    @sheet.update!(on_behalf_of_mode: :related_people, others_relationship_type_ids: [])
    assert @sheet.on_behalf_of_nobody_else?, "related people needs a ticked relationship"

    @sheet.update!(on_behalf_of_mode: :anyone)
    assert @sheet.on_behalf_of_anyone?
    @sheet.update!(others_relationship_type_ids: [ @parent_of.id ])
    assert @sheet.on_behalf_of_anyone?

    @sheet.update!(on_behalf_of_mode: :nobody_else)
    assert @sheet.on_behalf_of_related_people?
  end

  test "a value that isn't a mode is refused, not replaced" do
    assert_not @sheet.update(on_behalf_of_mode: "bogus")
    assert_includes @sheet.errors[:on_behalf_of_mode], "is not included in the list"
    assert @sheet.reload.on_behalf_of_nobody_else?
  end

  test "on behalf of choices are the answers to who it's for, and anyone on sheets open to anyone" do
    cashier = @sheet.signup_positions.create!(name: "Cashier")
    pizza = @sheet.signup_positions.create!(name: "Pizza", kind: :items)
    parent, student = person(:parent), person(:student)
    Relationship.create!(parent: parent, child: person(:outsider), relationship_type: @parent_of, created_by: person(:admin))
    ids = ->(people) { people.map(&:id).sort }

    assert_empty @sheet.on_behalf_of_choices_for(parent, parent, position: pizza)

    @sheet.update!(others_relationship_type_ids: [ @parent_of.id ])
    [ cashier, pizza ].each do |position|
      assert_equal ids.call(@sheet.for_choices_for(parent, position)), ids.call(@sheet.on_behalf_of_choices_for(parent, parent, position: position))
    end
    assert_equal ids.call([ student ]), ids.call(@sheet.on_behalf_of_choices_for(parent, student, position: cashier)), "family outside the audience isn't offered"
    assert_equal ids.call([ parent, student ]), ids.call(@sheet.on_behalf_of_choices_for(parent, parent)), "without a position, as at items"

    Membership.create!(person: parent, team: @students)
    assert_includes @sheet.reload.on_behalf_of_choices_for(parent, parent, position: cashier), person(:outsider), "a signer in the audience has all their family"

    @sheet.on_behalf_of_anyone!
    choices = @sheet.on_behalf_of_choices_for(parent, parent, position: cashier)
    assert_includes choices, person(:student2)
    assert_includes choices, person(:outsider)
  end

  test "who it's for: the signer, then their family" do
    cashier = @sheet.signup_positions.create!(name: "Cashier")
    pizza = @sheet.signup_positions.create!(name: "Pizza", kind: :items)
    parent, student, student2 = person(:parent), person(:student), person(:student2)
    Relationship.create!(parent: parent, child: student2, relationship_type: @parent_of, created_by: person(:admin))

    assert_equal [ student ], @sheet.for_choices_for(student, cashier), "no relationships ticked"
    assert_empty @sheet.for_choices_for(parent, cashier)

    @sheet.update!(others_relationship_type_ids: [ @parent_of.id ])
    assert_equal [ student, student2 ], @sheet.for_choices_for(parent, cashier), "a parent the sheet isn't open to can't take a place"
    assert_equal [ parent, student, student2 ], @sheet.for_choices_for(parent, pizza), "but brings items"

    Membership.create!(person: parent, team: @students)
    assert_equal [ parent, student, student2 ], @sheet.reload.for_choices_for(parent, cashier)
  end

  test "a signer the sheet isn't open to only brings items for family it is open to" do
    cashier = @sheet.signup_positions.create!(name: "Cashier")
    pizza = @sheet.signup_positions.create!(name: "Pizza", kind: :items)
    parent = person(:parent)

    assert_not @sheet.may_sign_up?(parent, parent, pizza)
    @sheet.update!(others_relationship_type_ids: [ @parent_of.id ])
    assert @sheet.may_sign_up?(parent, parent, pizza)
    assert_not @sheet.may_sign_up?(parent, parent, cashier)
    assert @sheet.may_sign_up?(parent, person(:student), cashier)
  end

  test "organizer team ids are the union of the person's grants" do
    worker = person(:worker)

    with_organizer_grants("") do
      assert_empty SignupSheet.organizer_team_ids(worker)
    end
    with_organizer_grants("Sheet Organizer") do
      assert_equal [ @concessions.id ], SignupSheet.organizer_team_ids(worker)
    end
    with_organizer_grants("Sheet Organizer > Club") do
      assert_equal [ @club.id, @concessions.id ].sort, SignupSheet.organizer_team_ids(worker).sort
    end
    with_organizer_grants("sheet organizer > Club\nAlcohol License > Org\nNo Such Badge > Org\n") do
      assert_equal [ @org.id, @club.id, @concessions.id ].sort, SignupSheet.organizer_team_ids(worker).sort
      assert_empty SignupSheet.organizer_team_ids(person(:student))
    end
  end

  test "only admin-assigned badges grant" do
    @organizer_badge.update!(permission: :added_by_manager_or_self)

    with_organizer_grants("Sheet Organizer > Club") do
      assert_empty SignupSheet.organizer_team_ids(person(:worker))
    end
  end

  test "organizers are the listed people, admins, and managers of the team or above" do
    with_organizer_grants("Sheet Organizer > Club") do
      sheet = SignupSheet.create!(title: "Bake Sale", team: @concessions, created_by: person(:worker))

      assert sheet.organizer?(person(:worker)), "the creator is the first organizer"
      assert sheet.organizer?(person(:admin))
      assert sheet.organizer?(person(:concessions_manager))
      assert_not sheet.organizer?(person(:student))
      assert_not @sheet.organizer?(person(:concessions_manager)), "managing a team below doesn't run the sheet"
    end
  end

  test "only grant holders who reach the team can be added as organizers" do
    with_organizer_grants("Sheet Organizer > Club") do
      assert @sheet.signup_sheet_organizers.create(person: person(:worker)).persisted?
      refused = @sheet.signup_sheet_organizers.create(person: person(:student))
      assert_match "must hold an organizer badge", refused.errors.full_messages.to_sentence
    end
  end

  test "self or relative" do
    assert @sheet.self_or_relative?(person(:parent), person(:parent))
    assert @sheet.self_or_relative?(person(:parent), person(:student))
    assert @sheet.self_or_relative?(person(:student), person(:parent))
    assert_not @sheet.self_or_relative?(person(:parent), person(:sibling))
    assert_equal SignupSheet::SELF_APPROVAL_REASON, @sheet.self_approval_reason(person(:student), person(:sibling))
    assert_nil @sheet.self_approval_reason(person(:worker), person(:student))
  end

  test "names are visible to organizers, and to people who can sign up unless the sheet limits them" do
    assert @sheet.names_visible_to?(person(:student))
    assert_not @sheet.names_visible_to?(person(:outsider))

    @sheet.names_organizers!
    assert_not @sheet.names_visible_to?(person(:student))
    assert @sheet.names_visible_to?(person(:admin))
  end
end
