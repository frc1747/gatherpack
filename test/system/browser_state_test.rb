require "application_system_test_case"

class BrowserStateTest < ApplicationSystemTestCase
  # Calls the cleanup directly: a single test can't see its own teardown, so
  # this doesn't prove the cleanup runs before the session reset.
  test "clearing the browser state empties the page origin's storage" do
    visit new_user_session_path
    page.execute_script("sessionStorage.setItem('left', 'behind'); localStorage.setItem('left', 'behind')")

    clear_browser_state
    visit new_user_session_path

    assert_nil page.evaluate_script("sessionStorage.getItem('left')")
    assert_nil page.evaluate_script("localStorage.getItem('left')")
  end
end
