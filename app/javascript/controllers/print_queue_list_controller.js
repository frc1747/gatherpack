import { Controller } from "@hotwired/stimulus"

const TOGGLE = "[data-action~='row-details#toggle']"
const FIELDS = "input:not([type=hidden]), select"

// The table of requests (print_queue/lists/_request), on the turbo frame
// around it. Take opens the row's details with its form showing, in place of
// the button. Changing Do first or Keep files loads the table again, so what
// was open, typed, scrolled and focused is put back.
export default class extends Controller {
  connect() {
    this.resized = new ResizeObserver(() => this.fit())
    this.resized.observe(this.element.parentElement)
    this.fit()
  }

  disconnect() {
    this.resized.disconnect()
  }

  take(event) {
    const form = document.getElementById(event.currentTarget.getAttribute("aria-controls"))
    this.openRow(form.closest("[data-row-details]").id)
    this.showForm(form, true)
    form.querySelector(FIELDS).focus()
  }

  cancel(event) {
    const form = event.currentTarget.closest("[data-take]")
    event.currentTarget.form.reset()
    this.showForm(form, false)
    this.takeButton(form).focus()
  }

  // Closing the details closes the form in them too.
  closed(event) {
    const toggle = event.target.closest(TOGGLE)
    if (!toggle || toggle.getAttribute("aria-expanded") === "true") return

    const form = document.getElementById(toggle.getAttribute("aria-controls")).querySelector("[data-take]")
    if (form) this.showForm(form, false)
  }

  // Before the button is disabled, which loses its focus.
  pressed(event) {
    this.button = event.detail.formSubmission.submitter?.id
  }

  remember() {
    this.before = {
      rows: this.all("[data-row-details]:not(.d-none)").map((row) => row.id),
      forms: this.all("[data-take]:not([hidden])").map((form) => form.id),
      fields: this.all(`[data-take]:not([hidden]) :is(${FIELDS})`).map((field) => [ field.id, field.value ]),
      left: this.scroller?.scrollLeft
    }
  }

  restore() {
    this.fit()
    if (!this.before) return

    const { rows, forms, fields, left } = this.before
    const here = (id) => id && this.element.querySelector(`#${CSS.escape(id)}`)
    rows.filter(here).forEach((id) => this.openRow(id))
    forms.map(here).filter(Boolean).forEach((form) => this.showForm(form, true))
    fields.forEach(([ id, value ]) => { if (here(id)) here(id).value = value })
    if (this.scroller) this.scroller.scrollLeft = left || 0
    if (document.activeElement === document.body) here(this.button)?.focus({ preventScroll: true })
    this.before = this.button = null
  }

  // private

  // The details are as wide as what shows of the table, not all of it.
  fit() {
    if (this.scroller) this.element.style.setProperty("--print-queue-list-width", `${this.scroller.clientWidth}px`)
  }

  openRow(id) {
    const toggle = this.element.querySelector(`${TOGGLE}[aria-controls="${id}"]`)
    toggle.setAttribute("aria-expanded", "true")
    document.getElementById(id).classList.remove("d-none")
  }

  showForm(form, shown) {
    form.hidden = !shown
    this.takeButton(form).hidden = shown
  }

  takeButton(form) {
    return this.element.querySelector(`button[aria-controls="${form.id}"]`)
  }

  all(selector) {
    return [ ...this.element.querySelectorAll(selector) ]
  }

  get scroller() {
    return this.element.querySelector(".table-responsive")
  }
}
