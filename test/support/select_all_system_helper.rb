# For system tests of lists with a "Select all" box (select_all_controller.js).
module SelectAllSystemHelper
  # Stimulus loads controllers after the page, so wait until select-all has
  # connected before clicking.
  def wait_for_select_all
    within_retries("select-all never connected") do
      evaluate_script(<<~JS)
        !!window.Stimulus?.getControllerForElementAndIdentifier(document.querySelector("[data-controller~='select-all']"), "select-all")
      JS
    end
  end

  def assert_select_all(state)
    expected = { ticked: [ true, false ], indeterminate: [ false, true ], clear: [ false, false ] }.fetch(state)
    script = "[document.getElementById('select_all').checked, document.getElementById('select_all').indeterminate]"
    within_retries("select_all should be #{state}") { evaluate_script(script) == expected }
  end

  private

  # Retries the block until it's true, for up to Capybara's wait time.
  def within_retries(message)
    page.document.synchronize do
      raise Capybara::ExpectationNotMet, message unless yield
    end
    assert true
  end
end
