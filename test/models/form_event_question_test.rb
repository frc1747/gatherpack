require "test_helper"
require_relative "../support/forms_world"
require_relative "../support/settings_test_helper"

# Event questions: one form asking Yes or No about several calendar events.
class FormEventQuestionTest < ActiveSupport::TestCase
  include FormsWorld
  include SettingsTestHelper

  setup do
    build_person_fields_world
    @away = Event.create!(name: "Away Meet", event_type: event_types(:one), team: @pack, location: "North Hall",
      start_time: 10.days.from_now.change(hour: 9), end_time: 12.days.from_now.change(hour: 17))
    @home = Event.create!(name: "Home Meet", event_type: event_types(:one), team: @den_a, start_time: 20.days.from_now.change(hour: 9))
    @slip = create_world_form("Travel Slip", include: [ @pack ])
    @going_away = ask(@away, required: true)
    @going_home = ask(@home, required: true)
  end

  def ask(event, form: @slip, **attributes)
    form.form_questions.create!(kind: :event_choice, event: event, **attributes)
  end

  def answer(subject, away:, home: "No", as: subject)
    respond(@slip, subject, as: as, answers: { "going_to_away_meet" => away, "going_to_home_meet" => home })
  end

  test "one form asks Yes or No about each of several events" do
    assert_equal [ "Going to Away Meet?", "Going to Home Meet?" ], [ @going_away, @going_home ].map(&:label)
    assert_equal FormQuestion::EVENT_CHOICES, @going_away.choice_list
    assert @going_away.answerable?

    submission = answer(:a1, away: "Yes")
    assert submission.active?
    assert_equal "Yes", submission.answer(@going_away)
    assert_equal "No", submission.answer(@going_home)
    response = @slip.form_responses.create!(subject: person(:a2))
    errors = response.start_submission!(person(:a2)).assign_answers({ "going_to_away_meet" => "Maybe" }, FormAccess.new(person(:a2), person(:a2), @slip))
    assert errors.key?("going_to_away_meet")
  end

  test "it needs an event on the form's branch, asked about once" do
    blank = @slip.form_questions.build(kind: :event_choice, label: "Going?")
    assert_not blank.valid?
    assert blank.errors.key?(:event)
    assert_not @slip.form_questions.build(kind: :event_choice, event: @away).valid?, "a second question about the same event"

    den_b = create_world_form("Den B Slip", team: @den_b)
    assert_not den_b.form_questions.build(kind: :event_choice, event: @home).valid?, "a sibling team's event"
    assert den_b.form_questions.build(kind: :event_choice, event: @away).valid?, "an event of a team above"
  end

  test "other kinds of question keep no event" do
    assert_nil @slip.form_questions.create!(kind: :input, label: "Name", data_type: :string, event: @away).event_id
  end

  test "the event can't change once it's answered" do
    answer(:a1, away: "Yes")
    other = Event.create!(name: "Other Meet", event_type: event_types(:one), team: @pack, start_time: 30.days.from_now)
    @going_away.reload.event = other
    assert_not @going_away.valid?
    assert @going_away.errors.key?(:event_id)
  end

  test "a submission keeps the event's name, time and place as submitted" do
    submission = answer(:a1, away: "Yes")
    kept = submission.content["questions"].find { |question| question["key"] == "going_to_away_meet" }["event"]
    assert_equal [ "Away Meet", "North Hall" ], kept.values_at("name", "location")
    assert_equal FormEventDetails.for(@away).time, kept["time"]

    @away.update!(location: "South Hall")
    assert_equal "North Hall", submission.reload.content["questions"].find { |question| question["key"] == "going_to_away_meet" }["event"]["location"]
  end

  test "the time is in the site's time zone wherever it's read" do
    event = Event.new(name: "Evening", start_time: Time.utc(2027, 1, 16, 1), end_time: Time.utc(2027, 1, 16, 3))
    with_settings(time_zone: "America/New_York") do
      assert_match(/8:00 PM/, Time.use_zone("UTC") { FormEventDetails.for(event).time })
      assert_match(/January 15, 2027/, FormEventDetails.for(event).time)
    end
  end

  test "the time reads as days and times" do
    text = ->(*times) { FormEventDetails.time_text(Event.new(name: "Meet", start_time: times[0], end_time: times[1])) }
    with_settings(time_zone: "UTC") do
      assert_equal "Tuesday, January 5, 2027, 9:00 AM", text.(Time.utc(2027, 1, 5, 9))
      assert_equal "Tuesday, January 5, 2027, 9:00 AM – 5:30 PM", text.(Time.utc(2027, 1, 5, 9), Time.utc(2027, 1, 5, 17, 30))
      assert_equal "Tue, January 5, 9:00 AM – Thu, January 7, 2027, 5:00 PM", text.(Time.utc(2027, 1, 5, 9), Time.utc(2027, 1, 7, 17))
    end
  end

  test "changing the event keeps answers complete unless people are asked to sign again" do
    answer(:a1, away: "Yes")
    @away.update!(location: "South Hall")
    assert @slip.reload.response_for(person(:a1)).complete?
    assert_not @slip.unpublished_changes?
    assert_equal 2, @slip.content_version

    @away.update!(start_time: @away.start_time + 1.hour, reconfirm_form_ids: [ @slip.id ])
    assert @slip.reload.response_for(person(:a1)).needs_reconfirmation?
  end

  test "changing the event returns answers waiting for a signature to draft" do
    add_signature(@slip, signer: "guardian")
    submission = answer(:a1, away: "Yes")
    assert submission.pending?

    @away.update!(location: "South Hall")
    assert submission.reload.draft?
  end

  test "changes that aren't shown, and forms nobody has answered, start no new version" do
    @away.update!(location: "South Hall")
    assert_equal 1, @slip.reload.content_version

    answer(:a1, away: "Yes")
    @away.update!(checkin_limit: 40, description: "Bring lunch")
    assert_equal 1, @slip.reload.content_version
  end

  test "each event's page data covers its own question" do
    answer(:a1, away: "Yes", home: "No")
    answer(:a2, away: "No", home: "Yes")
    away = EventForms.new(@away, viewer: person(:pack_leader))
    home = EventForms.new(@home, viewer: person(:pack_leader))

    assert_equal [ @slip ], away.forms
    assert_equal @going_away, away.intent_question
    assert_equal @going_home, home.intent_question
    assert_equal [ "Yes", "No", nil ], away.intent_counts.keys
    assert_equal [ 1, 1 ], away.intent_counts.values_at("Yes", "No")
    assert_equal [ person(:a1) ], away.people_answering("Yes")
    assert_equal [ person(:a2) ], home.expected_people
    assert_includes away.people_answering(nil), person(:b1)
  end

  test "an answer counts only once it's signed" do
    add_signature(@slip, signer: "guardian")
    answer(:a1, away: "Yes")
    unsigned = EventForms.new(@away, viewer: person(:pack_leader))
    assert_empty unsigned.expected_people
    assert_equal 0, unsigned.intent_counts["Yes"]
    assert_equal [ person(:a1) ], unsigned.unsigned_people
    assert_empty FormPopulation.from_params(ActionController::Parameters.new(event_id: @away.id), viewer: person(:pack_leader), form: @slip, forms: [ @slip ], events: Event.all).people

    sign(@slip, :a1, as: :parent_a1)
    signed = EventForms.new(@away, viewer: person(:pack_leader))
    assert_equal [ person(:a1) ], signed.expected_people
    assert_empty signed.unsigned_people
  end

  test "an event form's Are you coming? comes before a question on another form" do
    poll = create_world_form("Coming?", event: @away)
    coming = poll.form_questions.create!(kind: :intent, label: "Are you coming?")
    assert_equal coming, EventForms.new(@away, viewer: person(:pack_leader)).intent_question
  end

  test "the form's responses can start from who said Yes to one event" do
    answer(:a1, away: "Yes")
    answer(:a2, away: "No")
    population = FormPopulation.from_params(ActionController::Parameters.new(event_id: @away.id), viewer: person(:pack_leader), form: @slip, forms: [ @slip ], events: Event.all)
    assert_equal [ person(:a1) ], population.people
  end

  test "deleting the event keeps the question and its answers" do
    submission = answer(:a1, away: "Yes")
    @away.destroy!
    @going_away.reload
    assert_nil @going_away.event
    assert_equal "Yes", submission.reload.answer(@going_away)
    @going_away.move(:down)
    assert @going_away.reload.update(label: "Going to the away meet?")
    assert_equal [ "Going to Home Meet?" ], @slip.reload.duplicate!(title: "Copy").form_questions.map(&:label)
  end
end
