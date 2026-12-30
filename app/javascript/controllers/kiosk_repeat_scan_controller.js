import { Controller } from "@hotwired/stimulus"

// A hands-free scanner reads whatever is held in front of it again and again.
// A repeat would replace the person's screen: with "already used" for a phone
// code, which works once, or "already clocked in" for a card. Drop the same
// value for as long as it keeps coming. It counts again once it has been away
// this long; a phone code is never worth reading twice, so it gets longer.
// Kept outside the controller because each scan replaces the form.
const CARD_MS = 5000
const PHONE_CODE_MS = 10000
let last = { value: null, at: 0 }

export default class extends Controller {
  static values = { prefix: String }

  check(event) {
    const input = this.element.querySelector("input[name='time_kiosk[token_value]']")
    const value = input.value.trim().toUpperCase()
    if (!value) return

    const away = Date.now() - last.at
    const repeat = value === last.value && away < (value.startsWith(this.prefixValue) ? PHONE_CODE_MS : CARD_MS)
    last = { value, at: Date.now() }
    if (!repeat) return

    event.preventDefault()
    event.stopImmediatePropagation()
    input.value = ""
  }
}
