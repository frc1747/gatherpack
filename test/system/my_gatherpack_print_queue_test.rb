require "application_system_test_case"
require "support/print_queue_world"

# 3D prints on the My GatherPack home page, on a phone.
class MyGatherpackPrintQueueSystemTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers
  include PrintQueueWorld

  setup do
    # The app builds URLs for localhost; browse there so redirects stay on-host.
    @always_include_port = Capybara.always_include_port
    Capybara.app_host = "http://localhost"
    Capybara.always_include_port = true
    page.driver.browser.manage.window.resize_to(390, 844)
    @world = build_print_queue_world
    @restore = SettingsTestHelper.apply(print_queue_settings(@world, feature_my_gatherpack: "true"))
    PrintQueue::Current.reset
  end

  teardown do
    @restore&.call
    PrintQueue::Current.reset
    page.driver.browser.manage.window.resize_to(1400, 1400)
    Capybara.app_host = nil
    Capybara.always_include_port = @always_include_port
  end

  test "a ready print's row opens the request, and only its button says they got it" do
    print = print_at(@world, :ready, title: "Camera bracket")
    print_request = print.print_part.print_request
    sign_in @world.requester.user
    visit root_path

    assert_operator find_button("Got it").native.size.height, :>=, 44
    assert page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth")
    find("[data-home-column=todo] .mg-row-detail", text: "Ready: Print shelf").click
    assert_predicate print.reload, :ready?
    within("[data-home-column=todo]") { click_link "Camera bracket" }
    assert_current_path print_queue_request_path(print_request)

    visit root_path
    click_button "Got it"
    assert_text "Picked up 1 × Bracket."
    assert_current_path root_path
    assert_no_selector "[data-home-column=todo] .mg-row"
    assert_predicate print.reload, :collected?
  end
end
