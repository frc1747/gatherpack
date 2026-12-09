require "test_helper"
require_relative "../support/forms_world"
require_relative "../support/settings_test_helper"

# Who has to act next on a form, as the Weekly Infodump's "To do" lists it.
# In the world A1 is ParentA1's ward and has their own login; the default
# form asks the Pack (students and leaders, not parents) and is open to
# family.
class FormNextStepTest < ActiveSupport::TestCase
  include FormsWorld
  include SettingsTestHelper

  setup do
    build_person_fields_world
  end

  test "a reader who can respond fills in their own form" do
    form = create_world_form
    item = to_dos(:a1).sole
    assert_item item, person: :a1, text: "Fill in <strong>Meal Choices</strong>", link: edit_link(form, :a1)
  end

  test "a reader signs their own form once it's filled in" do
    form = create_world_form
    add_signature(form, signer: "subject")
    respond(form, :a1, as: :a1, answers: {})

    item = to_dos(:a1).sole
    assert_item item, person: :a1, text: "Sign <strong>Meal Choices</strong>", link: show_link(form, :a1)
  end

  test "a ward's form the ward can respond to is under the ward" do
    form = create_world_form
    item = to_dos(:parent_a1).sole
    assert_item item, person: :a1, text: "Fill in <strong>Meal Choices</strong>", link: edit_link(form, :a1)
  end

  test "a ward's form only guardians can fill in is under the reader" do
    form = create_world_form(respond: "guardians", read: "guardians")
    item = to_dos(:parent_a1).sole
    assert_item item, person: :parent_a1, text: "Fill in <strong>Meal Choices</strong> for A1", link: edit_link(form, :a1)
    assert_empty to_dos(:a1), "A1 can't act on it"
  end

  test "a ward's form moves to the reader once the ward submits and a guardian's signature is left" do
    form = create_world_form
    add_choice(form, "Sandwich", [ "Slim 1", "Big John" ])
    add_signature(form, signer: "guardian")
    assert_item to_dos(:parent_a1).sole, person: :a1, text: "Fill in <strong>Meal Choices</strong>", link: edit_link(form, :a1)

    respond(form, :a1, as: :a1, answers: {})
    assert_item to_dos(:parent_a1).sole, person: :parent_a1, text: "Sign <strong>Meal Choices</strong> for A1", link: show_link(form, :a1)
  end

  test "a ward's form waiting on a leader's paper signature stays under the ward" do
    form = create_world_form
    add_signature(form, signer: "leader")
    respond(form, :a1, as: :a1, answers: {})

    item = to_dos(:parent_a1).sole
    assert_item item, person: :a1, text: "<strong>Meal Choices</strong>: waiting for a leader&#39;s signature (paper) on Consent",
      link: show_link(form, :a1)
  end

  test "a reader's own form waiting on a guardian reads as waiting" do
    form = create_world_form
    add_signature(form, signer: "guardian")
    respond(form, :a1, as: :a1, answers: {})

    assert_item to_dos(:a1).sole, person: :a1, text: "<strong>Meal Choices</strong>: waiting for a guardian&#39;s signature on Consent",
      link: show_link(form, :a1)
  end

  test "a form with no deadline is listed every time until it's complete, then left out" do
    form = create_world_form
    add_signature(form, signer: "guardian")
    assert_nil to_dos(:parent_a1).sole.due
    assert_equal 1, to_dos(:parent_a1).size, "still listed a week later"

    respond(form, :a1, as: :a1, answers: {})
    sign(form, :a1, as: :parent_a1)
    assert form.response_for(person(:a1)).complete?
    assert_empty to_dos(:parent_a1)
    assert_empty to_dos(:a1)
  end

  test "the due date is the deadline's date in the site's time zone" do
    with_settings(time_zone: "Eastern Time (US & Canada)") do
      create_world_form(closes_at: Time.utc(2030, 3, 6, 2, 0))
      assert_equal Date.new(2030, 3, 5), to_dos(:a1).sole.due
    end
  end

  test "a withdrawn response is owed again" do
    form = create_world_form
    respond(form, :a1, as: :a1, answers: {})
    assert_empty to_dos(:a1)

    form.response_for(person(:a1)).active_submission.withdraw!(by: person(:a1))
    assert_item to_dos(:a1).sole, person: :a1, text: "Fill in <strong>Meal Choices</strong>", link: edit_link(form, :a1)
  end

  test "closed forms, forms past their deadline, drafts and forms not asking anyone in the family are left out" do
    create_world_form("Closed", status: :closed)
    create_world_form("Draft", status: :draft)
    create_world_form("Den B only", include: [ @den_b ])
    past = create_world_form("Past deadline")
    past.update_columns(closes_at: 1.hour.ago)

    assert_empty to_dos(:parent_a1)
  end

  test "a student with their own login and their guardian each see the form under the student" do
    form = create_world_form
    assert_item to_dos(:a1).sole, person: :a1, text: "Fill in <strong>Meal Choices</strong>", link: edit_link(form, :a1)
    assert_item to_dos(:parent_a1).sole, person: :a1, text: "Fill in <strong>Meal Choices</strong>", link: edit_link(form, :a1)
  end

  test "two wards' forms and the guardian's own each go under whoever acts" do
    relate_world(:parent_a1, :a2, @parent_of)
    form = create_world_form(include: [ @pack, person(:parent_a1) ])
    add_choice(form, "Sandwich", [ "Slim 1", "Big John" ])
    add_signature(form, signer: "guardian_if_minor")
    respond(form, :a2, as: :a2, answers: {})

    items = to_dos(:parent_a1).map { |item| [ item.person.first_name, item.text.to_s ] }
    assert_equal [
      [ "ParentA1", "Fill in <strong>Meal Choices</strong>" ],
      [ "A1", "Fill in <strong>Meal Choices</strong>" ],
      [ "ParentA1", "Sign <strong>Meal Choices</strong> for A2" ]
    ], items
  end

  test "wards who share a first name are named in full" do
    twin = Person.create!(first_name: "A1", last_name: "Twin")
    Membership.create!(person: twin, team: @den_a)
    Relationship.create!(parent: person(:parent_a1), child: twin, relationship_type: @parent_of, created_by: person(:admin))
    create_world_form(respond: "guardians", read: "guardians")

    texts = to_dos(:parent_a1).map { |item| item.text.to_s }
    assert_equal [ "Fill in <strong>Meal Choices</strong> for A1 World", "Fill in <strong>Meal Choices</strong> for A1 Twin" ].sort, texts.sort
  end

  test "a form only the student and their leaders may see isn't listed for the guardian" do
    form = create_world_form(respond: "self_and_leaders", read: "self_and_leaders")
    assert_empty to_dos(:parent_a1)
    assert_item to_dos(:a1).sole, person: :a1, text: "Fill in <strong>Meal Choices</strong>", link: edit_link(form, :a1)

    add_signature(form, signer: "leader")
    respond(form, :a1, as: :a1, answers: {})
    assert_empty to_dos(:parent_a1), "nor its waiting state"
  end

  test "a waiting form the reader may not see isn't listed" do
    guardians = create_world_form("Guardian Form", respond: "guardians", read: "guardians")
    add_signature(guardians, signer: "leader")
    respond(guardians, :a1, as: :parent_a1, answers: {})
    leaders = create_world_form("Leader Notes", respond: "leaders", read: "leaders")
    add_signature(leaders, signer: "leader")
    respond(leaders, :a1, as: :den_a_leader, answers: {})

    assert_empty to_dos(:a1)
    assert_equal [ "<strong>Guardian Form</strong>: waiting for a leader&#39;s signature (paper) on Consent" ], to_dos(:parent_a1).map { |item| item.text.to_s }
  end

  test "an answer only a guardian can give moves a ward's submitted form to the guardian" do
    form = create_world_form
    add_choice(form, "Parent Phone", [ "Home", "Mobile" ], required: true, write_permission: "guardians")
    respond(form, :a1, as: :a1, answers: {})

    assert_item to_dos(:parent_a1).sole, person: :parent_a1, text: "Fill in <strong>Meal Choices</strong> for A1", link: edit_link(form, :a1)
    assert_item to_dos(:a1).sole, person: :a1, text: "<strong>Meal Choices</strong>: waiting for an answer to Parent Phone",
      link: show_link(form, :a1)
  end

  test "a reader's own form waits on a guardian's answer before asking the reader to sign" do
    form = create_world_form
    add_choice(form, "Parent Phone", [ "Home", "Mobile" ], required: true, write_permission: "guardians")
    add_signature(form, signer: "subject")
    respond(form, :a1, as: :a1, answers: {})

    assert_item to_dos(:a1).sole, person: :a1,
      text: "<strong>Meal Choices</strong>: waiting for an answer to Parent Phone and the person&#39;s own signature on Consent",
      link: show_link(form, :a1)
    assert_item to_dos(:parent_a1).sole, person: :parent_a1, text: "Fill in <strong>Meal Choices</strong> for A1", link: edit_link(form, :a1)
  end

  test "a ward's form waits on a leader's answer before the guardian is asked to sign" do
    form = create_world_form
    add_choice(form, "Leader Check", [ "Done" ], required: true, write_permission: "leaders")
    add_signature(form, signer: "guardian")
    respond(form, :a1, as: :a1, answers: {})

    assert_item to_dos(:parent_a1).sole, person: :a1,
      text: "<strong>Meal Choices</strong>: waiting for an answer to Leader Check and a guardian&#39;s signature on Consent",
      link: show_link(form, :a1)
  end

  test "a question the reader may not see is named only by who answers it" do
    form = create_world_form
    add_choice(form, "Confidential Review", [ "Done" ], required: true, read_permission: "leaders", write_permission: "leaders")
    add_choice(form, "Custody Notes", [ "None" ], required: true, read_permission: "guardians", write_permission: "guardians")
    respond(form, :a1, as: :a1, answers: {})

    assert_item to_dos(:a1).sole, person: :a1,
      text: "<strong>Meal Choices</strong>: waiting for an answer from a leader and an answer from a guardian", link: show_link(form, :a1)
    assert_item to_dos(:parent_a1).sole, person: :parent_a1, text: "Fill in <strong>Meal Choices</strong> for A1", link: edit_link(form, :a1)

    respond(form, :a1, as: :parent_a1, answers: { "custody_notes" => "None" })
    assert_item to_dos(:parent_a1).sole, person: :a1,
      text: "<strong>Meal Choices</strong>: waiting for an answer from a leader", link: show_link(form, :a1)
  end

  test "a form whose only question a guardian can change goes to the guardian" do
    with_settings(feature_person_fields: "true") do
      photo_release = create_world_field("Photo Release", read: "family", write: "guardians")
      form = create_world_form
      add_profile_question(form, photo_release, "update_profile")

      assert_empty to_dos(:a1)
      assert_item to_dos(:parent_a1).sole, person: :parent_a1, text: "Fill in <strong>Meal Choices</strong> for A1", link: edit_link(form, :a1)
    end
  end

  test "a form with nothing for the ward to answer, only a guardian's signature, goes to the guardian" do
    form = create_world_form
    add_signature(form, signer: "guardian")

    assert_empty to_dos(:a1)
    assert_item to_dos(:parent_a1).sole, person: :parent_a1, text: "Fill in <strong>Meal Choices</strong> for A1", link: edit_link(form, :a1)
  end

  test "a signature someone could give doesn't count before there's an answer they can write" do
    guardian_answers = create_world_form("Guardian Answers")
    add_choice(guardian_answers, "Parent Phone", [ "Home", "Mobile" ], required: true, write_permission: "guardians")
    add_signature(guardian_answers, signer: "subject")
    leader_answers = create_world_form("Leader Answers")
    add_choice(leader_answers, "Leader Check", [ "Done" ], required: true, write_permission: "leaders")
    add_signature(leader_answers, signer: "guardian")

    assert_empty to_dos(:a1)
    assert_item to_dos(:parent_a1).sole, person: :parent_a1, text: "Fill in <strong>Guardian Answers</strong> for A1",
      link: edit_link(guardian_answers, :a1)
  end

  test "a hidden question only leaders can see or change waits on a leader" do
    with_settings(feature_person_fields: "true") do
      form = create_world_form
      add_choice(form, "Sandwich", [ "Slim 1" ])
      add_choice(form, "Leader Read", [ "Done" ], required: true, read_permission: "leaders")
      add_profile_question(form, create_world_field("Leader Field", read: "leaders", write: "leaders"), "update_profile", required: true)
      respond(form, :a1, as: :a1, answers: { "sandwich" => "Slim 1" })

      assert_equal [ "<strong>Meal Choices</strong>: waiting for an answer from a leader" ], to_dos(:a1).map { |item| item.text.to_s }
      assert_equal [ "<strong>Meal Choices</strong>: waiting for an answer from a leader" ], to_dos(:parent_a1).map { |item| item.text.to_s }
    end
  end

  test "a guardian who can read but not respond is linked to the response page" do
    form = create_world_form(respond: "self_and_leaders", read: "family")
    assert_item to_dos(:parent_a1).sole, person: :a1, text: "Fill in <strong>Meal Choices</strong>", link: show_link(form, :a1)
    assert_item to_dos(:a1).sole, person: :a1, text: "Fill in <strong>Meal Choices</strong>", link: edit_link(form, :a1)

    add_choice(form, "Shirt Size", [ "S", "M" ], required: true, write_permission: "self")
    add_choice(form, "Leader Check", [ "Done" ], required: true, write_permission: "self_and_leaders")
    respond(form, :a1, as: :den_a_leader, answers: { "leader_check" => "Done" })
    assert_item to_dos(:parent_a1).sole, person: :a1, text: "Fill in <strong>Meal Choices</strong>", link: show_link(form, :a1)
  end

  test "a form only leaders can fill in isn't listed for the family" do
    create_world_form("Leaders Respond", respond: "leaders", read: "family")
    questions = create_world_form("Leaders Answer")
    add_choice(questions, "Leader Check", [ "Done" ], required: true, write_permission: "leaders")

    assert_empty to_dos(:a1)
    assert_empty to_dos(:parent_a1)
  end

  test "an answer only the student can give stays with the student, linking to the fill-in page" do
    form = create_world_form
    add_choice(form, "Shirt Size", [ "S", "M" ], required: true, write_permission: "self")
    respond(form, :a1, as: :parent_a1, answers: {})

    assert_item to_dos(:a1).sole, person: :a1, text: "Fill in <strong>Meal Choices</strong>", link: edit_link(form, :a1)
    assert_item to_dos(:parent_a1).sole, person: :a1, text: "Fill in <strong>Meal Choices</strong>", link: edit_link(form, :a1)
  end

  test "an answer nobody in the family can give reads as waiting under the student" do
    form = create_world_form
    add_choice(form, "Leader Notes", [ "Fine" ], required: true, write_permission: "self_and_leaders", read_permission: "self_and_leaders")
    add_choice(form, "Leader Check", [ "Done" ], required: true, write_permission: "leaders", read_permission: "family")
    respond(form, :a1, as: :a1, answers: { "leader_notes" => "Fine" })

    assert_item to_dos(:parent_a1).sole, person: :a1, text: "<strong>Meal Choices</strong>: waiting for an answer to Leader Check",
      link: show_link(form, :a1)
  end

  test "a re-confirmation reads Review, and once submitted waits on the guardian's signature" do
    form = create_world_form
    add_choice(form, "Sandwich", [ "Slim 1", "Big John" ])
    add_signature(form, signer: "guardian")
    respond(form, :a1, as: :a1, answers: {})
    sign(form, :a1, as: :parent_a1)
    form.update!(description: "New rules.")
    assert form.publish_changes!(reconfirm: true)
    assert form.response_for(person(:a1)).needs_reconfirmation?

    assert_item to_dos(:parent_a1).sole, person: :a1, text: "Review <strong>Meal Choices</strong>", link: edit_link(form, :a1)

    respond(form, :a1, as: :a1, answers: {})
    assert form.response_for(person(:a1)).needs_reconfirmation?, "still needs re-confirmation while it waits"
    assert_item to_dos(:parent_a1).sole, person: :parent_a1, text: "Sign <strong>Meal Choices</strong> for A1", link: show_link(form, :a1)
  end

  test "wards with missing names are never named blank" do
    last_only = Person.create!(last_name: "Solo")
    nameless = Person.create!
    sam = Person.create!(first_name: "Sam", last_name: "Carter")
    sam_alone = Person.create!(first_name: "Sam")

    names = FormNextStep.ward_names([ last_only, nameless, sam, sam_alone ])
    assert_equal "Solo", names[last_only.id]
    assert_equal nameless.identifier_name.to_s, names[nameless.id]
    assert_equal [ "Sam Carter", "Sam" ], [ names[sam.id], names[sam_alone.id] ]
    assert names.values.all?(&:present?)
  end

  test "Remind links to the same places" do
    form = create_world_form
    add_signature(form, signer: "guardian")
    respond(form, :a1, as: :a1, answers: {})
    sender = FormReminderSender.new(form, [ person(:a1), person(:a2) ])

    assert_includes sender.body(person(:parent_a1)), show_link(form, :a1)
    assert_includes sender.body(person(:a2)), edit_link(form, :a2)
    assert_equal show_link(form, :a1), FormNextStep.new(form).link_for(person(:a1))
  end

  private

  def to_dos(reader)
    FormNextStep.to_dos(person(reader))
  end

  def assert_item(item, person:, text:, link:)
    assert_equal [ person(person).id, "Forms", text, link ], [ item.person.id, item.kind, item.text.to_s, item.link ]
  end

  def edit_link(form, subject)
    Rails.application.routes.url_helpers.edit_form_response_url(form, person(subject).id)
  end

  def show_link(form, subject)
    Rails.application.routes.url_helpers.form_response_url(form, person(subject).id)
  end
end
