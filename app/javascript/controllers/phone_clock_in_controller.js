import { Controller } from "@hotwired/stimulus"

// How often to ask whether the code was scanned.
const SCANNED_EVERY_MS = 1000
// How long to keep asking about a code after a new one replaces it. The old one
// still works for a while, so it may be the one the scanner read.
const REPLACED_MS = 5000

// Shows the person's clock-in code and replaces it before it runs out. Once
// the kiosk has scanned it, a green check takes its place, so a hands-free
// scanner has nothing left to read. The code is also taken off the screen
// whenever it can't be kept current: while the page is in the background, when
// a new one can't be fetched, or once the page has been open a few minutes.
export default class extends Controller {
  static targets = ["code", "countdown", "scanned", "status", "button"]
  static values = { url: String, scannedUrl: String, refresh: Number, showFor: Number }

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
      this.show()
    } else {
      this.stop()
    }
  }

  show() {
    this.scannedTarget.hidden = true
    this.shownAt = Date.now()
    this.keepAwake()
    this.refresh()
  }

  async refresh() {
    if (Date.now() - this.shownAt >= this.showForValue) return this.pause()

    clearTimeout(this.timer)
    this.request?.abort()
    const request = this.request = new AbortController()
    this.buttonTarget.hidden = true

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
      this.statusTarget.textContent = ""
      this.replaced = { id: this.codeId, until: Date.now() + REPLACED_MS }
      this.codeId = this.codeTarget.querySelector("[data-code-id]")?.dataset.codeId
      this.watch()
      this.countDown()
      this.timer = setTimeout(() => this.refresh(), this.refreshValue)
    } catch {
      if (request !== this.request) return

      this.stop()
      this.statusTarget.textContent = "Couldn't get a code. Check your connection, reload the page to sign in again, or use your card."
      this.buttonTarget.hidden = false
    }
  }

  // Seconds until the next code, beside this one.
  countDown() {
    clearInterval(this.countdownTimer)
    const end = Date.now() + this.refreshValue
    const draw = () => { this.countdownTarget.textContent = `${Math.max(Math.ceil((end - Date.now()) / 1000), 0)}s` }

    draw()
    this.countdownTarget.hidden = false
    this.countdownTimer = setInterval(draw, 250)
  }

  // Asks again only after the last answer, so a slow connection gets one
  // question at a time. A failed one is skipped: the code still works.
  watch() {
    clearTimeout(this.watchTimer)
    const watching = this.watching = {}

    this.watchTimer = setTimeout(async () => {
      const scanned = await this.askScanned()
      if (watching !== this.watching) return

      if (scanned) {
        this.done()
      } else {
        this.watch()
      }
    }, SCANNED_EVERY_MS)
  }

  async askScanned() {
    const ids = [this.codeId, Date.now() < this.replaced?.until ? this.replaced.id : null].filter(Boolean)

    try {
      const query = new URLSearchParams(ids.map((id) => ["ids[]", id]))
      const response = await fetch(`${this.scannedUrlValue}?${query}`, {
        headers: { Accept: "application/json" }, cache: "no-store", redirect: "error", signal: AbortSignal.timeout(5000)
      })
      return response.ok && (await response.json()).scanned
    } catch {
      return false
    }
  }

  // No button: they're done. Opening the page again, or coming back to it,
  // shows a new code.
  done() {
    this.stop()
    this.scannedTarget.hidden = false
    this.statusTarget.textContent = "Scanned. Check the kiosk's screen."
  }

  pause() {
    this.stop()
    this.statusTarget.textContent = "Tap Show code when you're at the scanner."
    this.buttonTarget.hidden = false
  }

  stop() {
    clearTimeout(this.timer)
    clearTimeout(this.watchTimer)
    clearInterval(this.countdownTimer)
    this.countdownTarget.hidden = true
    this.watching = null
    this.codeId = null
    this.replaced = null
    this.request?.abort()
    this.request = null
    this.codeTarget.replaceChildren()
    this.wakeLock?.release().catch(() => {})
    this.wakeLock = null
  }

  // Keeps the screen on while waiting in line, where the browser can.
  async keepAwake() {
    if (this.wakeLock && !this.wakeLock.released) return

    try {
      this.wakeLock = await navigator.wakeLock?.request("screen")
    } catch {
      this.wakeLock = null
    }
  }
}
