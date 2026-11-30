import { Controller } from "@hotwired/stimulus"

// The nonce the page was loaded with. A Content Security Policy keeps that
// nonce until the next full page load, even though Turbo swaps the csp-nonce
// meta tag for each page it renders, so read it once, now.
const meta = document.querySelector("meta[name='csp-nonce']")
const nonce = meta && (meta.nonce || meta.content)

// A widget's body. In "replace" mode it moves the content into a shadow root
// with only the widget's own CSS, so app and theme rules don't reach it
// (theme CSS variables still do). Then it runs the widget's JavaScript as
// function (root, widget) { ... }. If that returns a function, it is called
// when the widget goes away (leaving the page, or the widget reloading).
//
// The code comes in an inert script element. It is defined through a new
// script element carrying the page's nonce, not eval, so it runs under a
// Content Security Policy without 'unsafe-eval'.
export default class extends Controller {
  static targets = [ "content", "code" ]
  static values = { id: String, title: String, mode: String, stylesheet: String }

  connect() {
    const root = this.modeValue === "replace" ? this.shadowRoot() : this.element
    if (!this.hasCodeTarget || this.codeTarget.textContent.trim() === "") return

    const widget = {
      id: this.idValue,
      title: this.titleValue,
      refresh: () => this.element.closest("turbo-frame")?.reload()
    }

    try {
      const cleanup = this.define()(root, widget)
      if (typeof cleanup === "function") this.cleanup = cleanup
    } catch (error) {
      console.error(`Widget "${this.titleValue}" (${this.idValue}) failed:`, error)
    }
  }

  disconnect() {
    if (!this.cleanup) return

    try {
      this.cleanup()
    } catch (error) {
      console.error(`Widget "${this.titleValue}" (${this.idValue}) failed to clean up:`, error)
    }
    this.cleanup = null
  }

  // The widget's code as a function. The script only defines it, so the one
  // error it can raise is a syntax error, which is thrown here instead of
  // being reported as uncaught.
  define() {
    const script = document.createElement("script")
    if (nonce) script.nonce = nonce
    script.textContent = `document.currentScript.widgetCode = function (root, widget) {\n${this.codeTarget.textContent}\n}`

    let syntaxError = null
    const onError = (event) => {
      syntaxError = event.error
      event.preventDefault()
    }
    window.addEventListener("error", onError)
    try {
      document.head.append(script)
    } finally {
      window.removeEventListener("error", onError)
      script.remove()
    }

    if (syntaxError) throw syntaxError
    if (typeof script.widgetCode !== "function") throw new Error("its code was blocked (check the Content Security Policy)")
    return script.widgetCode
  }

  shadowRoot() {
    if (this.element.shadowRoot) return this.element.shadowRoot

    const shadow = this.element.attachShadow({ mode: "open" })
    const style = document.createElement("style")
    style.textContent = this.stylesheetValue
    shadow.append(style)
    if (this.hasContentTarget) shadow.append(this.contentTarget.content.cloneNode(true))
    return shadow
  }
}
