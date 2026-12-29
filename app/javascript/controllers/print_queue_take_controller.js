import { Controller } from "@hotwired/stimulus"

// Choosing a day beside "Pick a date" also chooses "Pick a date".
export default class extends Controller {
  static targets = [ "pick" ]

  pick(event) {
    if (event.target.value) this.pickTarget.checked = true
  }
}
