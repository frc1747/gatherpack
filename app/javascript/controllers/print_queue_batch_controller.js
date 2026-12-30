import { Controller } from "@hotwired/stimulus"

// Moves several prints on together. The ticked ones share a button only when
// their next step is the same; otherwise the message says which print is at
// which step. Without JavaScript every step's button shows, and the server
// refuses prints that can't make it.
export default class extends Controller {
  static targets = [ "item", "panel", "message" ]

  connect() {
    this.update()
  }

  update() {
    const ticked = this.itemTargets.filter((item) => item.checked)
    const steps = [ ...new Set(ticked.map((item) => item.dataset.step)) ]
    // A hidden step's fields aren't sent along with another's.
    this.panelTargets.forEach((panel) => { panel.hidden = panel.disabled = steps.length !== 1 || panel.dataset.step !== steps[0] })
    this.messageTarget.textContent = this.words(ticked, steps)
  }

  words(ticked, steps) {
    if (ticked.length === 0) return "Tick several to move them on together."
    if (steps.length === 1) return `${ticked.length} ticked.`

    const waiting = ticked.map((item) => `${item.dataset.name} needs ${item.dataset.step}`)
    return `These can't move together: ${waiting.join(", ")}.`
  }
}
