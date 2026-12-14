import { Controller } from "@hotwired/stimulus"

// A widget's body. In "replace" mode it moves the content into a shadow root
// with only the widget's own CSS, so app and theme rules don't reach it
// (theme CSS variables still do). Then it runs the widget's JavaScript as
// function (root, widget) { ... }. If that returns a function, it is called
// when the widget goes away (leaving the page, or the widget reloading).
//
// The code comes from the server as a script, /widgets/<id>/code.js, which
// defines the function in window.GatherPackWidgets. Nothing on the page is
// ever turned into script, so this runs under a Content Security Policy with
// neither 'unsafe-eval' nor a nonce. The version (when the widget last
// changed) is part of the key, so an edited widget's reload gets new code.
export default class extends Controller {
  static targets = [ "content" ]
  static values = { id: String, title: String, mode: String, stylesheet: String, version: String }

  async connect() {
    const root = this.modeValue === "replace" ? this.shadowRoot() : this.element
    if (this.versionValue === "") return

    const widget = {
      id: this.idValue,
      title: this.titleValue,
      refresh: () => this.element.closest("turbo-frame")?.reload()
    }

    const connection = this.connection = {}
    try {
      const code = await this.load()
      // Gone (or connected again) while the code loaded.
      if (this.connection !== connection) return

      const cleanup = code(root, widget)
      if (typeof cleanup === "function") this.cleanup = cleanup
    } catch (error) {
      if (this.connection !== connection) return

      console.error(`Widget "${this.titleValue}" (${this.idValue}) failed:`, error)
    }
  }

  disconnect() {
    this.connection = null
    if (!this.cleanup) return

    try {
      this.cleanup()
    } catch (error) {
      console.error(`Widget "${this.titleValue}" (${this.idValue}) failed to clean up:`, error)
    }
    this.cleanup = null
  }

  // The widget's code as a function, loaded once per version.
  load() {
    const key = `${this.idValue}:${this.versionValue}`
    const loaded = window.GatherPackWidgets?.[key]
    if (loaded) return Promise.resolve(loaded)

    const url = new URL(`/widgets/${encodeURIComponent(this.idValue)}/code.js`, window.location.origin)
    url.searchParams.set("v", this.versionValue)

    return new Promise((resolve, reject) => {
      const script = document.createElement("script")
      script.src = url.href

      // A syntax error in the code is reported to the window, not the
      // script; take it, so it's logged with the widget's name instead.
      let syntaxError = null
      const onError = (event) => {
        if (event.filename !== url.href) return
        syntaxError = event.error
        event.preventDefault()
      }
      const done = () => {
        window.removeEventListener("error", onError)
        script.remove()
        const code = window.GatherPackWidgets?.[key]
        if (typeof code === "function") resolve(code)
        else reject(syntaxError || new Error("its code didn't load"))
      }

      window.addEventListener("error", onError)
      script.addEventListener("load", done)
      script.addEventListener("error", done)
      document.head.append(script)
    })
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
