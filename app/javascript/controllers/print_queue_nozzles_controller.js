import { Controller } from "@hotwired/stimulus"

// The nozzles on the printer form. Without this script there's one blank row
// to fill in, and the server leaves out rows whose Remove is pressed.
export default class extends Controller {
  static targets = [ "list", "template", "row", "add" ]

  connect() {
    this.addTarget.hidden = false
  }

  add() {
    this.listTarget.insertAdjacentHTML("beforeend", this.templateTarget.innerHTML.replaceAll("NEW_ROW", `new${Date.now()}`))
    const row = this.rowTargets.at(-1)
    if (this.rowTargets.length === 1) this.default(row).checked = true
    row.querySelector("input").focus()
  }

  // The first one left becomes the default when the default goes.
  remove(event) {
    const row = event.target.closest("[data-print-queue-nozzles-target=row]")
    const wasDefault = this.default(row).checked
    row.remove()
    if (wasDefault && this.hasRowTarget) this.default(this.rowTarget).checked = true
    this.addTarget.focus()
  }

  default(row) {
    return row.querySelector("input[type=radio]")
  }
}
