import { Controller } from "@hotwired/stimulus"

const FIELDS = "input:not([type=hidden]), select, textarea, summary"

// A step's button (print_queue/_step), which its form takes the place of.
// Pressing it moves to the form's first field; Cancel empties the form and
// brings the button back.
export default class extends Controller {
  pressed() {
    this.wasPressed = true
  }

  // Also runs for one that's open when the page loads, which takes no focus.
  toggled() {
    if (this.element.open && this.wasPressed) {
      [ ...this.element.querySelectorAll(FIELDS) ].find((field) => field.offsetParent)?.focus()
    }
    this.wasPressed = false
  }

  close(event) {
    const form = event.currentTarget.form
    form?.reset()
    // What follows from a field (print_queue_printed_controller.js) does again.
    form?.querySelectorAll("input[type=number]").forEach((field) => field.dispatchEvent(new Event("input", { bubbles: true })))
    this.element.open = false
    this.element.querySelector("summary").focus()
  }
}
