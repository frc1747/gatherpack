require "application_system_test_case"
require_relative "../support/signups_world"

class SignupsTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers
  include SignupsWorld

  setup do
    travel_to Time.zone.parse("2026-10-01 12:00")
    build_signups_world
    @sheet = create_world_sheet(description: "Help run the stand.")
    @sheet.signup_positions.create!(name: "Cashier", capacity: 3)
  end

  test "a member signs up, then cancels" do
    sign_in person(:student).user
    visit signup_sheet_path(@sheet)

    click_on "Sign up"
    fill_in "Anything the organizers should know?", with: "Running late"
    click_button "Sign up"

    assert_text "You're signed up for Cashier."
    within "#my_signups" do
      assert_text "Cashier"
    end
    assert_text "1 of 3 filled"

    accept_confirm("Cancel your sign-up for Sat Oct 24?") { click_on "Cancel sign-up" }

    assert_text "Your sign-up was cancelled."
    assert_no_selector "#my_signups"
    assert Signup.find_by!(person: person(:student)).cancelled?
  end

  test "on a sheet open to anyone, a member picks Someone else, then who by typing a name" do
    @sheet.on_behalf_of_anyone!
    sign_in person(:student).user
    visit signup_sheet_path(@sheet)

    click_on "Sign up"
    assert_no_selector "#on_behalf_of_picker"
    choose "Someone else…"
    find("#on_behalf_of_picker input[role=combobox]").fill_in(with: "Two")
    find("[role=option]", text: "StudentTwo World").click
    click_on "Sign up"

    assert_text "You're signed up for Cashier."
    assert_equal person(:student2), Signup.find_by!(person: person(:student)).on_behalf_of
  end

  test "a parent is asked who's doing it only for a child who could take the place" do
    Membership.create!(person: person(:parent), team: @students)
    @sheet.update!(others_relationship_type_ids: [ @parent_of.id ])
    sign_in person(:parent).user
    visit signup_sheet_path(@sheet)

    click_on "Sign up"
    assert_checked_field "Me (Parent)"
    assert_no_text "Who's doing it for"

    hidden_answer_disabled = "document.querySelector('#doer_for_#{person(:student).id}').disabled"
    assert page.evaluate_script(hidden_answer_disabled), "a hidden \"Who's doing it?\" isn't sent"
    choose "Student World"
    assert_text "Who's doing it for Student World?"
    assert_not page.evaluate_script(hidden_answer_disabled)
    within "#doer_for_#{person(:student).id}" do
      assert_checked_field "Student World"
      choose "Me"
    end
    choose "Me (Parent)"
    assert_no_text "Who's doing it for"
    choose "Student World"
    click_button "Sign up"

    assert_text "You're signed up for Cashier."
    signup = Signup.find_by!(on_behalf_of: person(:student))
    assert_equal person(:parent), signup.person
  end

  test "an organizer adds a date with no time yet, then sets its time" do
    restore = apply_settings(signups_organizers: "Sheet Organizer > Club")
    sign_in person(:worker).user
    @sheet.signup_sheet_organizers.create!(person: person(:worker))
    visit signup_sheet_path(@sheet)
    click_on "Edit"
    click_on "Dates"

    click_on "Add dates"
    find("select[name=dates_event_type_id] option[value='#{event_types(:one).id}']").select_option
    within "#date_row_0" do
      fill_in "Date", with: Date.new(2026, 11, 7)
      fill_in "Name", with: "Picnic"
    end
    click_on "Add these dates"

    assert_text "1 date added."
    within "#dates" do
      assert_text "Sat Nov 7, 2026, time not set yet"
      within find("li", text: "Picnic") do
        click_on "Edit"
      end
    end
    fill_in "Starts", with: Time.zone.parse("2026-11-07 11:00")
    fill_in "Ends", with: Time.zone.parse("2026-11-07 15:00")
    click_on "Save"

    assert_text "Picnic saved."
    within("#dates") { assert_text "Sat Nov 7, 2026 11:00 AM" }
  ensure
    restore&.call
  end
end
