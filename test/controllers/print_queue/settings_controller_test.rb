require "test_helper"
require "support/print_queue_world"

class PrintQueue::SettingsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include PrintQueueWorld

  setup do
    host! "localhost"
    @world = build_print_queue_world
  end

  def as(person)
    sign_out :user
    sign_in person.user if person
  end

  def save(**settings)
    patch print_queue_settings_path, params: { settings: settings }
  end

  test "only admins open or save it" do
    with_print_queue(@world) do
      (@world.people - [ @world.admin ]).each do |person|
        as person
        get print_queue_settings_path
        assert_redirected_to root_path, person.first_name
        save(prints_team: "")
        assert_redirected_to root_path
      end
      as nil
      save(prints_team: "")
      assert_redirected_to new_user_session_path
      assert_equal @world.printing.id, Settings[:prints_team]
    end
  end

  test "it explains where to put the team and who a blank means" do
    with_print_queue(@world, prints_team: "") do
      as @world.admin
      get print_queue_settings_path
      assert_response :success
      assert_select ".screen-state-line", /Choose who prints first/
      assert_select ".form-text", /Put this team directly under your main team\. Under another team, its members would also count as members of that one\./
      assert_select ".form-text", /Blank: everyone signed in, guardians too/
      %i[print_materials print_colors print_strengths print_pickup_places].each { |key| assert_select "a[href=?]", managed_list_path(key) }
    end
  end

  test "teams are saved by id, and blanks clear" do
    with_print_queue(@world, prints_team: "", prints_requesters: "") do
      as @world.admin
      save(prints_team: @world.printing.id, prints_requesters: { values: [ "", @world.robotics.id, @world.build.id ] }, prints_notices: "each", prints_keep_files_months: "6")
      assert_redirected_to print_queue_settings_path
      assert_equal @world.printing, PrintQueue::Config.print_team
      assert_equal [ @world.build, @world.robotics ].sort_by(&:id), PrintQueue::Config.requester_teams.sort_by(&:id)
      assert_equal [ :each, 6 ], [ PrintQueue::Config.notices, PrintQueue::Config.keep_files_months ]

      save(prints_requesters: { values: [ "" ] }, prints_keep_files_months: "")
      assert_nil PrintQueue::Config.requester_teams
      assert_nil PrintQueue::Config.keep_files_months
      assert_equal @world.printing, PrintQueue::Config.print_team
    end
  end

  test "a wrong value is refused, keeps the form as filled in and saves nothing" do
    with_print_queue(@world) do
      as @world.admin
      save(prints_team: SecureRandom.uuid, prints_requesters: { values: [ SecureRandom.uuid ] }, prints_notices: "often", prints_keep_files_months: "a while")
      assert_response :unprocessable_content
      assert_select ".alert-danger li", 4
      assert_select "input[name=?][value=?]", "settings[prints_keep_files_months]", "a while"
      assert_equal [ @world.printing.id, @world.robotics.id, "daily", "12" ], PrintQueue::SettingsController::KEYS.map { |key| Settings[key] }
    end
  end

  test "months to keep files are refused unless they're read back as typed" do
    with_print_queue(@world) do
      as @world.admin
      %w[00012 0 0000 12345 1.5].each do |months|
        save(prints_keep_files_months: months)
        assert_response :unprocessable_content, months
      end
      assert_equal 12, PrintQueue::Config.keep_files_months
      save(prints_keep_files_months: "0018")
      assert_equal 18, PrintQueue::Config.keep_files_months
    end
  end

  test "a saved team that's gone doesn't block the rest" do
    gone = SecureRandom.uuid
    with_print_queue(@world, prints_requesters: gone) do
      as @world.admin
      save(prints_requesters: { values: [ "", gone ] }, prints_notices: "off")
      assert_redirected_to print_queue_settings_path
      assert_equal [ gone, "off" ], [ Settings[:prints_requesters], Settings[:prints_notices] ]
    end
  end
end
