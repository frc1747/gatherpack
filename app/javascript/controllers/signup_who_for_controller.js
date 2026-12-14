import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="signup-who-for"
// In the sign up dialog, shows "Who's doing it?" for the person the sign-up
// is for, and the name picker once "Someone else…" is picked.
export default class extends Controller {
  static targets = ["doer", "picker"]

  connect() {
    this.toggle()
  }

  toggle() {
    const picked = this.element.querySelector("input[name='signup[on_behalf_of_id]']:checked")?.value
    // A hidden fieldset is disabled too, so its answer isn't sent.
    this.doerTargets.forEach((fieldset) => {
      fieldset.hidden = fieldset.dataset.forId !== picked
      fieldset.disabled = fieldset.hidden
    })
    if (this.hasPickerTarget) this.pickerTarget.hidden = picked !== "someone_else"
  }
}
