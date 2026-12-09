require "test_helper"
require_relative "../support/signups_world"

# The sheet's "Mention in the Weekly Infodump while places are open" choice.
class SignupSheetInfodumpChoiceTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include SignupsWorld

  LABEL = "Mention in the Weekly Infodump while places are open".freeze

  setup do
    host! "localhost"
    build_signups_world
    @sheet = create_world_sheet
    sign_in person(:admin).user
  end

  test "the edit page offers the choice under More choices while Summaries are on" do
    with_settings(feature_digests: "true") do
      get edit_signup_sheet_path(@sheet)
    end

    assert_response :success
    assert_select "details summary", "More choices"
    assert_select "details label", LABEL
    assert_select "details:not([open]) input[type=checkbox][name='signup_sheet[mention_in_infodump]']"
  end

  test "the choice opens More choices once it's ticked" do
    @sheet.update!(mention_in_infodump: true)
    with_settings(feature_digests: "true") do
      get edit_signup_sheet_path(@sheet)
    end

    assert_select "details[open] input[type=checkbox][name='signup_sheet[mention_in_infodump]'][checked]"
  end

  test "the choice isn't offered while Summaries are off" do
    get edit_signup_sheet_path(@sheet)

    assert_response :success
    assert_select "input[name='signup_sheet[mention_in_infodump]']", count: 0
  end

  test "saving the sheet saves the choice, and leaving it out keeps it" do
    with_settings(feature_digests: "true") do
      patch signup_sheet_path(@sheet), params: { signup_sheet: { title: "Snack Stand", mention_in_infodump: "1" } }
      assert_redirected_to signup_sheet_path(@sheet)
      assert @sheet.reload.mention_in_infodump?

      patch signup_sheet_path(@sheet), params: { signup_sheet: { title: "Renamed" } }
      assert @sheet.reload.mention_in_infodump?

      patch signup_sheet_path(@sheet), params: { signup_sheet: { mention_in_infodump: "0" } }
      assert_not @sheet.reload.mention_in_infodump?
    end
  end

  test "the choice is ignored while Summaries are off" do
    patch signup_sheet_path(@sheet), params: { signup_sheet: { title: "Renamed", mention_in_infodump: "1" } }
    assert_redirected_to signup_sheet_path(@sheet)
    assert_equal "Renamed", @sheet.reload.title
    assert_not @sheet.mention_in_infodump?

    @sheet.update!(mention_in_infodump: true)
    patch signup_sheet_path(@sheet), params: { signup_sheet: { mention_in_infodump: "0" } }
    assert @sheet.reload.mention_in_infodump?
  end
end
