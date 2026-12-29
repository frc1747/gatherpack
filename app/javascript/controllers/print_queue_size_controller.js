import { Controller } from "@hotwired/stimulus"

// A part's size. Just after an upload it's still being read, so this asks for
// it now and then until it's there, or the server says it wasn't read. On the
// request form it also follows the units chosen there.
const FIRST_WAIT = 1000
const LONGEST_WAIT = 15000
const MOST_TRIES = 20

export default class extends Controller {
  static targets = [ "inches" ]
  static values = { url: String }

  connect() {
    this.tries = 0
    this.units = this.element.closest("[data-part]")?.querySelector("select[name$='[units]']")
    this.unitsChanged = () => this.refresh()
    this.units?.addEventListener("change", this.unitsChanged)
    this.wait()
  }

  disconnect() {
    clearTimeout(this.timer)
    this.asking?.abort()
    this.units?.removeEventListener("change", this.unitsChanged)
  }

  inchesTargetConnected(button) {
    button.hidden = false
  }

  // Picks Inches under File units, as if the requester had.
  useInches() {
    if (!this.units) return

    this.units.value = "inches"
    this.units.dispatchEvent(new Event("change", { bubbles: true }))
  }

  wait() {
    clearTimeout(this.timer)
    if (!this.element.querySelector("[data-reading]") || this.tries >= MOST_TRIES) return

    const wait = Math.min(FIRST_WAIT * 1.5 ** this.tries, LONGEST_WAIT)
    this.tries += 1
    this.timer = setTimeout(() => this.refresh(), wait)
  }

  async refresh() {
    this.asking?.abort()
    const asking = this.asking = new AbortController()
    const url = new URL(this.urlValue, window.location.href)
    if (this.units) url.searchParams.set("units", this.units.value)
    try {
      const response = await fetch(url, { signal: asking.signal, credentials: "same-origin", headers: { Accept: "text/html" } })
      if (response.ok && !response.redirected) {
        const holder = document.createElement("div")
        holder.innerHTML = await response.text()
        this.element.replaceChildren(...holder.firstElementChild.childNodes)
      }
    } catch {
      // Asked again below, or a newer question replaced this one.
    }
    if (asking === this.asking) this.wait()
  }
}
