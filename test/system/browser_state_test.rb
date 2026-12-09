require "application_system_test_case"

class BrowserStateTest < ApplicationSystemTestCase
  test "clearing the browser state empties the page origin's storage and service workers" do
    visit new_user_session_path
    page.execute_script("sessionStorage.setItem('left', 'behind'); localStorage.setItem('left', 'behind')")
    assert_equal 1, service_worker_count(register: true)

    clear_browser_state
    visit new_user_session_path

    assert_nil page.evaluate_script("sessionStorage.getItem('left')")
    assert_nil page.evaluate_script("localStorage.getItem('left')")
    assert_equal 0, service_worker_count
  end

  private

  def service_worker_count(register: false)
    page.evaluate_async_script(<<~JS, register, pwa_service_worker_path)
      const [register, path, done] = arguments
      const registered = register ? navigator.serviceWorker.register(path) : Promise.resolve()
      registered.then(() => navigator.serviceWorker.getRegistrations()).then((registrations) => done(registrations.length))
    JS
  end
end
