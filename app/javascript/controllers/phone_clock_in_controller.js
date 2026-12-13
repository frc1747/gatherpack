import { Controller } from "@hotwired/stimulus"

// Shows the person's clock-in code and replaces it before it runs out. The
// code is taken off the screen whenever it can't be kept current: while the
// page is in the background, or when a new one can't be fetched.
export default class extends Controller {
  static targets = ["code", "status", "retry"]
  static values = { url: String, refresh: Number }

  connect() {
    this.onVisibility = this.onVisibility.bind(this)
    document.addEventListener("visibilitychange", this.onVisibility)
    this.onVisibility()
  }

  disconnect() {
    document.removeEventListener("visibilitychange", this.onVisibility)
    this.stop()
  }

  onVisibility() {
    if (document.visibilityState === "visible") {
      this.keepAwake()
      this.refresh()
    } else {
      this.stop()
    }
  }

  async refresh() {
    clearTimeout(this.timer)
    this.request?.abort()
    const request = this.request = new AbortController()
    this.retryTarget.hidden = true

    try {
      const response = await fetch(this.urlValue, {
        method: "POST",
        headers: { "X-CSRF-Token": document.querySelector("meta[name='csrf-token']")?.content || "", Accept: "text/html" },
        cache: "no-store",
        redirect: "error",
        signal: AbortSignal.any ? AbortSignal.any([request.signal, AbortSignal.timeout(10000)]) : request.signal
      })
      if (!response.ok) throw new Error(`HTTP ${response.status}`)
      const html = await response.text()
      if (request !== this.request) return

      this.codeTarget.innerHTML = html
      this.statusTarget.textContent = "This code works once and keeps changing, so a screenshot won't work."
      this.timer = setTimeout(() => this.refresh(), this.refreshValue)
    } catch {
      if (request !== this.request) return

      this.codeTarget.replaceChildren()
      this.statusTarget.textContent = "Couldn't get a code. Check your connection, reload the page to sign in again, or use your card."
      this.retryTarget.hidden = false
    }
  }

  stop() {
    clearTimeout(this.timer)
    this.request?.abort()
    this.request = null
    this.codeTarget.replaceChildren()
    this.wakeLock?.release().catch(() => {})
    this.wakeLock = null
  }

  // Keeps the screen on while waiting in line, where the browser can.
  async keepAwake() {
    try {
      this.wakeLock = await navigator.wakeLock?.request("screen")
    } catch {
      this.wakeLock = null
    }
  }
}
