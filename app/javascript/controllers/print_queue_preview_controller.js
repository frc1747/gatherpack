import { Controller } from "@hotwired/stimulus"

// View in 3D on a part's STL or 3MF. The viewer and the file are fetched only
// when asked for, the file from its usual download, and let go of on Close.
// On a phone a large file asks first.
export default class extends Controller {
  static targets = [ "open", "panel", "stage", "message", "ask", "hint" ]
  static values = { url: String, type: String, bytes: Number, askAbove: Number }

  disconnect() {
    this.letGo()
  }

  open() {
    this.panelTarget.hidden = false
    this.openTarget.hidden = true
    if (this.bytesValue > this.askAboveValue && this.onPhone()) {
      this.show("ask")
    } else {
      this.load()
    }
  }

  async load() {
    this.letGo()
    const loading = this.loading = new AbortController()
    this.say("Loading…")
    try {
      const [ { ModelViewer, readModel }, buffer ] = await Promise.all([ import("print_queue/model_viewer"), this.fetchFile(loading.signal) ])
      if (loading.signal.aborted) return

      const model = await readModel(buffer, this.typeValue)
      if (loading.signal.aborted) return

      this.show("stage")
      this.viewer = new ModelViewer(this.stageTarget, model)
      this.hintTarget.hidden = false
    } catch {
      if (!loading.signal.aborted) this.say("This file can't be shown here. Download it to look at it.")
    }
  }

  close() {
    this.reset()
    this.openTarget.focus()
  }

  // Also before Turbo keeps a copy of the page, which can't hold the canvas.
  reset() {
    this.letGo()
    this.panelTarget.hidden = true
    this.openTarget.hidden = false
  }

  letGo() {
    this.loading?.abort()
    this.viewer?.dispose()
    this.loading = this.viewer = null
  }

  async fetchFile(signal) {
    const response = await fetch(this.urlValue, { signal, credentials: "same-origin" })
    // Someone signed out meanwhile gets a page, not the file.
    if (!response.ok || response.redirected) throw new Error("Not the file")
    return response.arrayBuffer()
  }

  say(text) {
    this.messageTarget.textContent = text
    this.show("message")
  }

  // One of the stage, the message and the question.
  show(name) {
    for (const target of [ "stage", "message", "ask" ]) this[`${target}Target`].hidden = target !== name
    this.hintTarget.hidden = true
  }

  onPhone() {
    return window.matchMedia("(max-width: 767.98px), (pointer: coarse) and (max-height: 500px)").matches
  }
}
