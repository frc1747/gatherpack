import { Controller } from "@hotwired/stimulus"

// A hands-free scanner can read a phone held in front of it several times. A
// phone code works once, so the repeat would replace the person's screen with
// "already used". Drop the same phone code typed again within a few seconds.
// Kept outside the controller because each scan replaces the form.
const REPEAT_MS = 10000
let last = { value: null, at: 0 }

export default class extends Controller {
  static values = { prefix: String }

  check(event) {
    const input = this.element.querySelector("input[name='time_kiosk[token_value]']")
    const value = input.value.trim().toUpperCase()
    if (!value.startsWith(this.prefixValue)) return

    if (value === last.value && Date.now() - last.at < REPEAT_MS) {
      event.preventDefault()
      event.stopImmediatePropagation()
      input.value = ""
    } else {
      last = { value, at: Date.now() }
    }
  }
}
