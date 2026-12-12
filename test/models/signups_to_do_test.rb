require "test_helper"
require_relative "../support/signups_world"

# The Sign-ups part of the Weekly Infodump's "To do": upcoming places under
# the person taking them, and opted-in sheets that still need people.
class SignupsToDoTest < ActiveSupport::TestCase
  include SignupsWorld

  setup do
    travel_to Time.zone.parse("2026-10-20 12:00")
    build_signups_world
    @sheet = create_world_sheet
    @snacks = @sheet.signup_positions.create!(name: "Bottled water", kind: :items, capacity: 10, unit: "cases")
    @cashier = @sheet.signup_positions.create!(name: "Cashier", kind: :people, capacity: 2)
  end

  test "a place the parent took for their child shows once, under You, for the child" do
    give_wards(person(:parent), person(:student))
    create_world_signup(@snacks, :parent, on_behalf_of: person(:student), quantity: 2)

    item = SignupsToDo.new(person(:parent)).items.sole
    assert_equal person(:parent), item.person
    assert_equal "Sign-ups", item.kind
    assert_equal "<strong>Bottled water</strong> ×2, Snack Stand, for Student", item.text
    assert_equal Date.new(2026, 10, 24), item.due
    assert_equal Rails.application.routes.url_helpers.signup_sheet_url(@sheet), item.link

    body = section_for(person(:parent))
    assert_equal 1, body.scan("Bottled water").size
    assert_match "×2, Snack Stand, for Student</a>, due Sat Oct 24", body
    assert_match "<h3>You</h3><h4>Sign-ups</h4>", body
    assert_no_match "<h3>Student</h3>", body
  end

  test "a place the child took shows under the child, with the time for a people position" do
    give_wards(person(:parent), person(:student))
    create_world_signup(@cashier, :student)

    item = SignupsToDo.new(person(:parent)).items.sole
    assert_equal person(:student), item.person
    assert_equal "<strong>Cashier</strong> 10:00 AM, Snack Stand", item.text
    assert_match "<h3>Student</h3><h4>Sign-ups</h4>", section_for(person(:parent))
  end

  test "the child's own infodump lists their place under You" do
    create_world_signup(@cashier, :student)

    assert_equal [ person(:student) ], SignupsToDo.new(person(:student)).items.map(&:person)
  end

  test "same-day places stay in time order, before the day's sheets" do
    afternoon = create_world_event("Game Day Late", Time.zone.parse("2026-10-24 15:00"))
    morning = create_world_event("Game Day Early", Time.zone.parse("2026-10-24 08:00"))
    [ afternoon, morning ].each { |event| @sheet.signup_sheet_events.create!(event: event) }
    @sheet.sync_slots!
    other = create_world_sheet("Ticket Booth", mention_in_infodump: true)
    other.signup_positions.create!(name: "Seller", kind: :people, capacity: 1)
    early = create_world_sheet("Answer Desk", mention_in_infodump: true)
    early.signup_positions.create!(name: "Greeter", kind: :people, capacity: 1)

    create_world_signup(@cashier, :student, event: afternoon)
    create_world_signup(@cashier, :student)
    create_world_signup(@cashier, :student, event: morning)

    expected = [
      "<strong>Cashier</strong> 8:00 AM, Snack Stand",
      "<strong>Cashier</strong> 10:00 AM, Snack Stand",
      "<strong>Cashier</strong> 3:00 PM, Snack Stand",
      "<strong>Answer Desk</strong> still needs: Greeter",
      "<strong>Ticket Booth</strong> still needs: Seller"
    ]
    assert_equal expected, SignupsToDo.new(person(:student)).items.map(&:text)

    body = section_for(person(:student))
    found = expected.map { |text| body.index(text) }
    assert found.all?, "every line is in the section"
    assert_equal found.sort, found, "the section keeps the order"
  end

  test "cancelled sign-ups, past events and events beyond 14 days are left out" do
    later = create_world_event("Late Game", Time.zone.parse("2026-11-04 10:00"))
    past = create_world_event("Early Game", Time.zone.parse("2026-10-10 10:00"))
    near = create_world_event("Next Game", Time.zone.parse("2026-11-02 10:00"))
    [ later, past, near ].each { |event| @sheet.signup_sheet_events.create!(event: event) }
    @sheet.sync_slots!

    create_world_signup(@cashier, :student, status: :cancelled)
    create_world_signup(@cashier, :student, event: later)
    create_world_signup(@cashier, :student, event: past)
    create_world_signup(@cashier, :student, event: near)

    assert_equal [ Date.new(2026, 11, 2) ], SignupsToDo.new(person(:student)).items.map(&:due)
  end

  test "an archived sheet's places are left out" do
    create_world_signup(@cashier, :student)
    @sheet.archived!

    assert_empty SignupsToDo.new(person(:student)).items
  end

  test "a sheet that isn't opted in is never mentioned" do
    assert_empty SignupsToDo.new(person(:student)).items
  end

  test "an opted-in sheet is mentioned to an audience member whose family hasn't signed up" do
    @sheet.update!(mention_in_infodump: true)

    item = SignupsToDo.new(person(:student)).items.sole
    assert_equal person(:student), item.person
    assert_equal "<strong>Snack Stand</strong> still needs: Bottled water, Cashier", item.text
    assert_equal Date.new(2026, 10, 24), item.due
    assert_equal Rails.application.routes.url_helpers.signup_sheet_url(@sheet), item.link
    assert_empty SignupsToDo.new(person(:outsider)).items, "outside the audience"
    assert_empty SignupsToDo.new(person(:parent)).items, "outside the audience"
  end

  test "an opted-in sheet is skipped when the reader, a ward or a guardian has a place" do
    @sheet.update!(mention_in_infodump: true)

    give_wards(person(:worker), person(:student2))
    create_world_signup(@cashier, :student2)
    assert_empty sheet_lines(person(:worker)), "a ward signed up"

    give_guardians(person(:student), person(:parent))
    create_world_signup(@snacks, :parent)
    assert_empty sheet_lines(person(:student)), "a guardian signed up"

    give_wards(person(:concessions_manager), person(:sibling))
    create_world_signup(@snacks, :concessions_manager, on_behalf_of: person(:sibling))
    assert_empty sheet_lines(person(:concessions_manager)), "the reader signed up"
  end

  test "a cancelled family sign-up doesn't count" do
    @sheet.update!(mention_in_infodump: true)
    create_world_signup(@cashier, :student, status: :cancelled)

    assert_equal 1, sheet_lines(person(:student)).size
  end

  test "an opted-in sheet lists only positions that still need someone" do
    @sheet.update!(mention_in_infodump: true)
    create_world_signup(@snacks, :worker, quantity: 10)

    assert_equal "<strong>Snack Stand</strong> still needs: Cashier", sheet_lines(person(:student)).sole
  end

  test "a full, past, distant or closed event isn't mentioned" do
    @sheet.update!(mention_in_infodump: true)
    create_world_signup(@snacks, :worker, quantity: 10)
    create_world_signup(@cashier, :worker)
    create_world_signup(@cashier, :concessions_manager)
    assert_empty sheet_lines(person(:student)), "full"

    past = create_world_event("Early Game", Time.zone.parse("2026-10-10 10:00"))
    later = create_world_event("Late Game", Time.zone.parse("2026-11-04 10:00"))
    [ past, later ].each { |event| @sheet.signup_sheet_events.create!(event: event) }
    @sheet.sync_slots!
    assert_empty sheet_lines(person(:student)), "past and beyond 14 days"

    near = create_world_event("Next Game", Time.zone.parse("2026-11-02 10:00"))
    @sheet.signup_sheet_events.create!(event: near)
    @sheet.sync_slots!
    assert_equal 1, sheet_lines(person(:student)).size

    @sheet.closed!
    assert_empty sheet_lines(person(:student)), "closed"
  end

  test "a turned-off slot doesn't count, and a slot with no cap needs someone until it's taken" do
    @sheet.update!(mention_in_infodump: true)
    slot_for(@snacks).update!(disabled: true)
    @cashier.update!(capacity: nil)
    assert_equal "<strong>Snack Stand</strong> still needs: Cashier", sheet_lines(person(:student)).sole

    create_world_signup(@cashier, :worker)
    assert_empty sheet_lines(person(:student))
  end

  test "a family's place on a turned-off slot still counts as signed up" do
    @sheet.update!(mention_in_infodump: true)
    give_guardians(person(:student), person(:parent))
    create_world_signup(@snacks, :parent)
    slot_for(@snacks).update!(disabled: true)

    assert_empty sheet_lines(person(:student)), "a guardian's place on a turned-off slot"
    assert_empty sheet_lines(person(:parent)), "outside the audience"

    # Bottled water still needs people; Cashier, where student2 has a place, is off.
    slot_for(@snacks).update!(disabled: false)
    create_world_signup(@cashier, :student2)
    slot_for(@cashier).update!(disabled: true)
    assert_empty sheet_lines(person(:student2)), "their own place on a turned-off slot"
    assert_equal [ "<strong>Snack Stand</strong> still needs: Bottled water" ], sheet_lines(person(:worker))
  end

  test "a fulfilled family place counts as signed up, as it counts on the slot" do
    @sheet.update!(mention_in_infodump: true)
    give_guardians(person(:student), person(:parent))
    create_world_signup(@cashier, :parent, status: :fulfilled)

    assert_empty sheet_lines(person(:student))
  end

  test "a place someone outside the family took on the reader's behalf counts as signed up" do
    @sheet.update!(mention_in_infodump: true)
    create_world_signup(@cashier, :worker, on_behalf_of: person(:student))

    assert_empty sheet_lines(person(:student)), "on the reader's behalf"
    assert_equal 1, sheet_lines(person(:student2)).size, "someone else's behalf"
  end

  test "names five positions, then how many more" do
    @sheet.update!(mention_in_infodump: true)
    %w[ Chips Fruit Juice Napkins Plates ].each { |name| @sheet.signup_positions.create!(name: name, kind: :items, capacity: 1) }

    assert_match "still needs: Bottled water, Cashier, Chips, Fruit, Juice and 2 more", sheet_lines(person(:student)).sole
  end

  test "the To do section carries sign-ups only while Sign-up Sheets are on" do
    create_world_signup(@cashier, :student)
    assert_match "Cashier", section_for(person(:student))

    with_settings(feature_signups: "false") do
      assert_nil GatherPack::Digests.to_do_section(person(:student))
    end
  end

  private

  def give_wards(reader, *wards)
    reader.define_singleton_method(:wards) { Person.where(id: wards.map(&:id)) }
  end

  def give_guardians(reader, *guardians)
    reader.define_singleton_method(:guardians) { Person.where(id: guardians.map(&:id)) }
  end

  def sheet_lines(reader)
    SignupsToDo.new(reader).items.map(&:text).grep(/still needs/)
  end

  def section_for(reader)
    GatherPack::Digests.to_do_section(reader)&.body.to_s
  end
end
