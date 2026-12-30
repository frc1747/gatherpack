require "test_helper"
require_relative "../support/forms_world"
require_relative "../support/settings_test_helper"

class FormEventQuestionsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include FormsWorld
  include SettingsTestHelper

  setup do
    host! "localhost"
    build_person_fields_world
    @away = Event.create!(name: "Away Meet", event_type: event_types(:one), team: @pack, location: "North Hall", start_time: 10.days.from_now.change(hour: 9))
    @slip = create_world_form("Travel Slip", include: [ @pack ])
  end

  def add_question(**attributes)
    @question = @slip.form_questions.create!(kind: :event_choice, event: @away, required: true, body: "**Cost:** $20\n\nBring *lunch*.", **attributes)
  end

  def as(name)
    with_settings(feature_forms: "true") do
      sign_in person(name).user
      yield
    ensure
      sign_out :user
    end
  end

  test "a manager adds an event question from the Questions tab" do
    as(:pack_leader) do
      get edit_form_path(@slip, tab: "questions")
      assert_select "a[href=?]", new_form_question_path(@slip, kind: "event_choice"), text: "Add an event"
      get new_form_question_path(@slip, kind: "event_choice")
      assert_response :success
      assert_select "select[name='form_question[event_id]'] option[value=?]", @away.id
      post form_questions_path(@slip), params: { form_question: { kind: "event_choice", event_id: @away.id, label: "", required: "1" } }
      assert_redirected_to edit_form_path(@slip, tab: "questions")
      follow_redirect!
      assert_select "td", text: /Event \(Yes \/ No\).*North Hall/m
      post form_questions_path(@slip), params: { form_question: { kind: "event_choice", event_id: "" } }
      assert_response :unprocessable_entity
    end
    assert_equal "Going to Away Meet?", @slip.form_questions.sole.label
  end

  test "the form shows the event and asks Yes or No, and the submitted copy keeps the event" do
    add_question
    as(:a1) do
      get edit_form_response_path(@slip, person(:a1))
      assert_response :success
      assert_select "h3", text: "Away Meet"
      assert_select ".card-header", text: /North Hall/
      assert_select "dl dt", text: "Cost"
      assert_select "dl dd", text: "$20"
      assert_select "em", text: "lunch"
      assert_select "input[type=radio][name='form_response[answers][going_to_away_meet]']", count: 2
      patch form_response_path(@slip, person(:a1)), params: { form_response: { answers: { going_to_away_meet: "Yes" } }, submit: "Submit" }
      @away.update!(location: "South Hall")
      get form_response_path(@slip, person(:a1))
      assert_select "dt", text: /North Hall/
      get form_response_submission_path(@slip, person(:a1), @slip.response_for(person(:a1)).active_submission)
      assert_response :success
      assert_select ".card-header", text: /North Hall/
    end
  end

  test "the event page lists who is going, and Responses starts from them" do
    add_question
    respond(@slip, :a1, as: :a1, answers: { "going_to_away_meet" => "Yes" })
    respond(@slip, :a2, as: :a2, answers: { "going_to_away_meet" => "No" })
    as(:pack_leader) do
      get event_path(@away)
      assert_response :success
      assert_select "#event-forms", text: /Expected: 1 yes, 1 no/
      assert_select "#event-forms", text: /maybe/, count: 0
      assert_select "#event-forms details h4", text: "Yes (1)"
      assert_select "#event-forms a[href=?]", form_path(@slip, event_id: @away.id), text: "Responses"
      get form_path(@slip, event_id: @away.id)
      assert_response :success
      assert_select "#responses tbody tr", text: /#{Regexp.escape(person(:a1).identifier_name)}/
      assert_select "#responses tbody tr", text: /#{Regexp.escape(person(:a2).identifier_name)}/, count: 0
    end
    as(:a1) do
      get event_path(@away)
      assert_select "#event-forms", text: /Expected/, count: 0
    end
  end

  test "a Yes on a slip that isn't signed is shown apart and not counted" do
    add_question
    add_signature(@slip, signer: "guardian")
    respond(@slip, :a1, as: :a1, answers: { "going_to_away_meet" => "Yes" })
    as(:pack_leader) do
      get event_path(@away)
      assert_select "#event-forms", text: /Expected: 0 yes, 0 no, \d+ no answer, 1 not signed yet \(not counted\)/
      assert_select "#event-forms details h4", text: "Not signed yet (1)"
    end
  end

  test "saving an answered event asks whether people sign again" do
    add_question
    as(:pack_leader) do
      get edit_event_path(@away)
      assert_select "input[name=reconfirm_forms]", count: 0
    end
    respond(@slip, :a1, as: :a1, answers: { "going_to_away_meet" => "Yes" })
    as(:pack_leader) do
      get edit_event_path(@away)
      assert_select "input[name=reconfirm_forms][value='0'][checked]"
      patch event_path(@away), params: { event: { location: "South Hall" }, reconfirm_forms: "0" }
      assert @slip.reload.response_for(person(:a1)).complete?
      patch event_path(@away), params: { event: { location: "East Hall" }, reconfirm_forms: "1" }
      assert @slip.reload.response_for(person(:a1)).needs_reconfirmation?
    end
  end
end
