import { Controller } from "@hotwired/stimulus"

// Asks what happens to the rest only when fewer came out than were taken.
export default class extends Controller {
  static targets = [ "good", "rest" ]
  static values = { total: Number }

  connect() {
    this.update()
  }

  update() {
    const good = this.goodTarget.value.trim()
    const short = good !== "" && Number(good) < this.totalValue
    this.restTarget.hidden = !short
    this.restTarget.querySelectorAll("input").forEach((input) => { input.required = short })
  }
}
