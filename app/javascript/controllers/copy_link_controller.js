import { Controller } from "@hotwired/stimulus"

// Copies a link to the clipboard and says how that went in an alert where
// the page shows its flash messages, since the button may sit in a menu
// that closes on click. Without the Clipboard API (a page not served over
// HTTPS), it copies from a hidden text box. When neither works, the alert
// shows the link to copy by hand.
export default class extends Controller {
  static values = { url: String }

  async copy(event) {
    event.preventDefault()
    if (await this.copied()) {
      this.alert("Link copied", "alert-info", "fa-circle-info")
    } else {
      this.alert(`Couldn't copy; the link is ${this.urlValue}`, "alert-warning", "fa-triangle-exclamation")
    }
  }

  async copied() {
    try {
      await navigator.clipboard.writeText(this.urlValue)
      return true
    } catch {
      return this.copyFromTextBox()
    }
  }

  copyFromTextBox() {
    const box = document.createElement("textarea")
    box.value = this.urlValue
    box.setAttribute("readonly", "")
    box.style.position = "fixed"
    box.style.opacity = "0"
    document.body.appendChild(box)
    box.select()
    let copied = false
    try {
      copied = document.execCommand("copy")
    } catch {
      copied = false
    }
    box.remove()
    return copied
  }

  // A dismissible alert like the layout's flash messages, in the same spot:
  // just above the page's main content, replacing an earlier one of ours.
  alert(text, alertClass, iconClass) {
    const main = document.querySelector("main")
    if (!main) return

    document.getElementById("copy-link-alert")?.remove()
    const holder = document.createElement("div")
    holder.id = "copy-link-alert"
    holder.className = "my-3"
    const alert = document.createElement("div")
    alert.className = `alert ${alertClass} alert-dismissible fade show`
    alert.setAttribute("role", "alert")
    const icon = document.createElement("i")
    icon.className = `bi flex-shrink-0 me-2 fa-solid ${iconClass}`
    const close = document.createElement("button")
    close.type = "button"
    close.className = "btn-close"
    close.setAttribute("data-bs-dismiss", "alert")
    close.setAttribute("aria-label", "Close")
    alert.append(icon, document.createTextNode(text), close)
    holder.append(alert)
    main.before(holder)
  }
}
