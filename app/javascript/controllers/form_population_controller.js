import { Controller } from "@hotwired/stimulus"

// Choosing who's on a printable list or tally: changing a choice's own
// setting selects that choice. Picking people by a question takes two steps,
// a form and then one of its questions, and only the chosen question's
// answers show. The pickers show only while "answered" is picked; a lazy
// frame inside them loads when they first show.
export default class extends Controller {
  static targets = [ "form", "question", "answers", "pickers" ]

  choose(event) {
    const radio = this.element.querySelector(`input[type=radio][name=who][value="${event.target.dataset.who}"]`)
    if (radio) radio.checked = true
    this.reveal()
  }

  connect() {
    this.reveal()
  }

  // The pickers' fields are off while "Everyone the form asks" is picked,
  // so Show doesn't send a question left over from before.
  reveal() {
    if (!this.hasPickersTarget) return
    const answered = this.element.querySelector("input[type=radio][name=who][value=answered]")?.checked
    this.pickersTarget.hidden = !answered
    this.pickersTarget.querySelectorAll("input, select").forEach((field) => { field.disabled = !answered })
    if (!answered) return
    if (this.hasFormTarget) this.showQuestions()
    this.pickersTarget.querySelector("turbo-frame[loading=lazy]")?.setAttribute("loading", "eager")
  }

  // One question list per form; only the chosen form's is shown and sent.
  showQuestions() {
    const form = this.formTarget.value
    this.questionTargets.forEach((element) => {
      const shown = element.dataset.form === form
      element.hidden = !shown
      element.disabled = !shown
      if (!shown) element.value = ""
    })
    this.showAnswers()
  }

  showAnswers() {
    const question = this.questionTargets.find((element) => !element.disabled)
    const chosen = question ? question.value : ""
    this.answersTargets.forEach((element) => { element.hidden = element.dataset.question !== chosen })
  }
}
