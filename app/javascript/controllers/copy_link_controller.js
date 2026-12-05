import { Controller } from "@hotwired/stimulus"

// Copies a link to the clipboard, and says so on the button for a moment.
// Without the Clipboard API (a page not served over HTTPS), it falls back to
// copying from a hidden text box.
export default class extends Controller {
  static values = { url: String }

  async copy(event) {
    event.preventDefault()
    try {
      await navigator.clipboard.writeText(this.urlValue)
    } catch {
      this.copyFromTextBox()
    }
    this.confirm()
  }

  copyFromTextBox() {
    const box = document.createElement("textarea")
    box.value = this.urlValue
    box.setAttribute("readonly", "")
    box.style.position = "fixed"
    box.style.opacity = "0"
    document.body.appendChild(box)
    box.select()
    document.execCommand("copy")
    box.remove()
  }

  confirm() {
    if (this.original === undefined) this.original = this.element.innerHTML
    this.element.textContent = "Link copied"
    clearTimeout(this.timer)
    this.timer = setTimeout(() => { this.element.innerHTML = this.original }, 2000)
  }

  disconnect() {
    clearTimeout(this.timer)
    if (this.original !== undefined) this.element.innerHTML = this.original
  }
}
