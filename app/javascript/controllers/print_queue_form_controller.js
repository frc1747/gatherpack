import { Controller } from "@hotwired/stimulus"

// The 3D print request form. Files upload one at a time, each with a progress
// bar, and become parts of the draft; the first one starts the draft. A draft
// also saves itself a moment after the requester stops typing. Every button
// that leaves the form waits for saves and uploads under way, and stops once
// if something didn't work since the last one (this.problem), so nobody sends
// a request without a file they think is on it.
// Without this script the same fields go with the form's own buttons.
const NOT_ADDED = "A file wasn't added. See why beside it, then press again to go on without it."
const NOT_REMOVED = "Something wasn't removed. Press again to go on with it still there."

export default class extends Controller {
  static targets = [ "parts", "uploads", "uploadTemplate", "drop", "link", "status" ]
  static values = {
    autosave: Boolean,
    filesUrl: String,
    partsUrl: String,
    maxSize: Number,
    tooBig: String,
    delay: { type: Number, default: 800 }
  }

  connect() {
    this.saving = null
    this.dirty = false
    this.sending = false
    // What went wrong and hasn't been pointed out yet.
    this.problem = null
    // Uploads and removals, one after the other.
    this.queue = Promise.resolve()
    this.waiting = 0
    // Any chosen before this was ready.
    this.element.querySelectorAll("input[type=file][data-upload]").forEach((input) => this.uploadFrom(input))
  }

  disconnect() {
    clearTimeout(this.timer)
  }

  // -- Saving the draft ------------------------------------------------------

  changed(event) {
    if (!this.autosaveValue || this.sending || event.target.type === "file" || event.target.closest("[data-print-queue-form-target=link]")) return

    this.dirty = true
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.save(), this.delayValue)
  }

  // Resolves to whether everything typed so far is saved. What isn't stays
  // dirty, so the next save or Close tries again.
  save() {
    clearTimeout(this.timer)
    if (this.saving) {
      this.dirty = true
      return this.saving
    }
    this.dirty = false
    this.setStatus("Saving…")
    this.saving = this.saveNow().then((saved) => {
      this.saving = null
      return saved && this.dirty && !this.sending ? this.save() : saved
    })
    return this.saving
  }

  async saveNow() {
    const body = new FormData(this.element)
    // Files upload on their own, and a link is added with its button.
    for (const name of [ ...body.keys() ]) {
      if (body.get(name) instanceof File || name.startsWith("print_request[link]")) body.delete(name)
    }
    try {
      const response = await fetch(this.element.action, { method: "POST", body, headers: this.headers(), credentials: "same-origin" })
      const data = await response.json().catch(() => ({}))
      if (!response.ok || !data.update_url) {
        this.dirty = true
        this.setStatus(`Not saved yet: ${(data.errors || [ "try again." ]).join(" ")}`, true)
        return false
      }
      this.draftStarted(data)
      this.setStatus("Draft saved")
      return true
    } catch {
      this.dirty = true
      this.setStatus("Not saved yet: check your connection.", true)
      return false
    }
  }

  // The draft exists now: later saves change it instead of making another.
  draftStarted(data) {
    if (this.filesUrlValue) return

    this.filesUrlValue = data.files_url
    this.partsUrlValue = data.parts_url
    this.element.action = data.update_url
    const method = document.createElement("input")
    Object.assign(method, { type: "hidden", name: "_method", value: "patch" })
    this.element.prepend(method)
    // The form's own token was made for creating; the page's works anywhere.
    const token = this.csrfToken()
    const field = this.element.querySelector("input[name=authenticity_token]")
    if (token && field) field.value = token
    history.replaceState(history.state, "", data.edit_url)
  }

  async ensureDraft() {
    if (!this.filesUrlValue) await this.save()
    return Boolean(this.filesUrlValue)
  }

  submit(event) {
    clearTimeout(this.timer)
    if (!this.saving && this.waiting === 0 && !this.problem) {
      this.sending = true
      return
    }
    event.preventDefault()
    if (this.sending) return

    this.sending = true
    const submitter = event.submitter
    this.setStatus(this.waiting > 0 ? "Finishing the uploads first…" : "Saving…")
    this.settled().then(() => {
      // Not sending until the form really goes: the browser stops it here,
      // without a word to this script, when a field isn't valid.
      this.sending = false
      if (this.stopForProblem()) return

      this.setStatus("")
      this.element.requestSubmit(submitter)
    })
  }

  // Points out what went wrong, the first time only.
  stopForProblem() {
    if (!this.problem) return false

    this.setStatus(this.problem, true)
    this.problem = null
    return true
  }

  // Answered, or never reached the server: either way typing saves again.
  submitted() {
    this.sending = false
  }

  // Once nothing is uploading or saving, including what joined meanwhile.
  async settled() {
    while (this.saving || this.waiting > 0) {
      await this.saving
      await this.queue
    }
  }

  // The draft saves itself, so Close saves what's pending, then leaves. It
  // stays when that can't be saved; the status says why.
  async close(event) {
    event.preventDefault()
    const url = event.currentTarget.href
    do {
      await this.queue
      if ((this.dirty || this.saving) && !(await this.save())) return
    } while (this.waiting > 0 || this.dirty || this.saving)
    if (this.stopForProblem()) return

    window.Turbo ? window.Turbo.visit(url) : window.location.assign(url)
  }

  // -- Files -----------------------------------------------------------------

  dragOver(event) {
    event.preventDefault()
    this.dropTarget.classList.add("is-over")
  }

  dragLeave() {
    this.dropTarget.classList.remove("is-over")
  }

  drop(event) {
    event.preventDefault()
    this.dragLeave()
    ;[ ...event.dataTransfer.files ].forEach((file) => this.enqueue(file, "part"))
  }

  filesChosen(event) {
    this.uploadFrom(event.target)
  }

  uploadFrom(input) {
    const part = input.closest("[data-part]")?.dataset.part
    const files = [ ...input.files ]
    // Uploaded here, so not sent again with the form.
    input.value = ""
    files.forEach((file) => this.enqueue(file, input.dataset.upload, input.dataset.url, part))
  }

  enqueue(file, kind, url, part) {
    const row = this.uploadTemplateTarget.content.firstElementChild.cloneNode(true)
    row.querySelector("[data-upload-name]").textContent = file.name
    row.querySelector("[data-upload-percent]").textContent = "Waiting"
    this.uploadsTarget.append(row)
    if (file.size > this.maxSizeValue) {
      this.uploadFailed(row, this.tooBigValue)
      return
    }
    this.inOrder(() => this.upload(file, row, kind, url, part))
  }

  inOrder(work) {
    this.waiting += 1
    this.queue = this.queue.then(work).catch(() => { this.problem = NOT_ADDED }).finally(() => { this.waiting -= 1 })
    return this.queue
  }

  async upload(file, row, kind, url, part) {
    if (!(await this.ensureDraft())) {
      this.uploadFailed(row, "Not uploaded: the draft couldn't be started. Try again.")
      return
    }
    const body = new FormData()
    body.append("file", file)
    const { ok, status, data } = await this.sendFile(url || this.filesUrlValue, body, row)
    if (ok && data.html) {
      row.remove()
      this.showPart(kind === "part" ? null : part, data.html)
      this.setStatus(this.autosaveValue ? "Draft saved" : "File added")
    } else if (data.errors) {
      this.uploadFailed(row, data.errors.join(" "))
    } else if (status === 413) {
      this.uploadFailed(row, this.tooBigValue)
    } else {
      this.uploadFailed(row, status === 0 ? "Not uploaded: check your connection, then try again." : "Not uploaded. Try again.")
    }
  }

  // fetch can't report how much has been sent, so this is the older way.
  sendFile(url, body, row) {
    const bar = row.querySelector("[data-upload-bar]")
    const percent = row.querySelector("[data-upload-percent]")
    return new Promise((resolve) => {
      const request = new XMLHttpRequest()
      const done = () => {
        let data = {}
        try { data = JSON.parse(request.responseText) || {} } catch { /* a page, not an answer */ }
        resolve({ ok: request.status >= 200 && request.status < 300, status: request.status, data })
      }
      request.upload.addEventListener("progress", (event) => {
        if (!event.lengthComputable) return
        bar.value = (event.loaded / event.total) * 100
        percent.textContent = event.loaded < event.total ? `${Math.floor(bar.value)}%` : "Checking"
      })
      request.addEventListener("load", done)
      request.addEventListener("error", done)
      request.addEventListener("abort", done)
      request.open("POST", url)
      Object.entries(this.headers()).forEach(([ name, value ]) => request.setRequestHeader(name, value))
      request.send(body)
    })
  }

  uploadFailed(row, message) {
    this.problem = NOT_ADDED
    row.querySelector("[data-upload-bar]").remove()
    row.querySelector("[data-upload-percent]").textContent = ""
    row.querySelector("[data-upload-problem]").textContent = message
  }

  // -- Parts -----------------------------------------------------------------

  // Adds a part, or swaps one for a fresh copy that keeps what's typed in it.
  showPart(id, html) {
    const holder = document.createElement("div")
    holder.innerHTML = html
    const fresh = holder.firstElementChild
    const shown = id && this.part(id)
    if (shown) {
      shown.querySelectorAll("input:not([type=file]):not([type=hidden]), select, textarea").forEach((field) => {
        const same = [ ...fresh.elements ].find((other) => other.name === field.name)
        if (same) same.value = field.value
      })
      fresh.querySelector("details[data-more]").open = shown.querySelector("details[data-more]").open
      shown.replaceWith(fresh)
    } else {
      this.partsTarget.append(fresh)
    }
  }

  part(id) {
    return this.partsTarget.querySelector(`[data-part="${id}"]`)
  }

  removePart(event) {
    event.preventDefault()
    if (!window.confirm(event.currentTarget.dataset.question)) return

    const part = event.target.closest("[data-part]")
    this.inOrder(async () => {
      if (await this.request(part.dataset.partUrl, "DELETE")) {
        this.part(part.dataset.part)?.remove()
      } else {
        this.problem = NOT_REMOVED
      }
    })
  }

  removeFile(event) {
    event.preventDefault()
    const { url, question } = event.currentTarget.dataset
    if (!window.confirm(question)) return

    const id = event.target.closest("[data-part]").dataset.part
    this.inOrder(async () => {
      const data = await this.request(url, "DELETE")
      if (data) {
        this.showPart(id, data.html)
      } else {
        this.problem = NOT_REMOVED
      }
    })
  }

  // A link that's refused stays in its box and goes with the form, so it's
  // not a problem to stop for.
  addLink(event) {
    event.preventDefault()
    const field = (name) => this.linkTarget.querySelector(`[data-link="${name}"]`)
    const problem = field("problem")
    problem.textContent = ""
    this.inOrder(async () => {
      if (!(await this.ensureDraft())) return

      const body = new FormData()
      body.append("part[url]", field("url").value)
      body.append("part[name]", field("name").value)
      const data = await this.request(this.partsUrlValue, "POST", body, problem)
      if (!data) return

      this.showPart(null, data.html)
      field("url").value = ""
      field("name").value = ""
      this.linkTarget.open = false
    })
  }

  // -- Helpers ---------------------------------------------------------------

  // The answer, or null with the reason shown.
  async request(url, method, body, problem) {
    let errors
    try {
      const response = await fetch(url, { method, body, headers: this.headers(), credentials: "same-origin" })
      const data = await response.json().catch(() => ({}))
      if (response.ok && data.id) return data
      errors = data.errors || [ "That didn't work. Try again." ]
    } catch {
      errors = [ "Check your connection, then try again." ]
    }
    if (problem) {
      problem.textContent = errors.join(" ")
    } else {
      this.setStatus(errors.join(" "), true)
    }
    return null
  }

  headers() {
    const token = this.csrfToken()
    return { Accept: "application/json", ...(token ? { "X-CSRF-Token": token } : {}) }
  }

  csrfToken() {
    return document.querySelector("meta[name=csrf-token]")?.content
  }

  setStatus(text, problem = false) {
    this.statusTarget.textContent = text
    this.statusTarget.classList.toggle("text-danger", problem)
    this.statusTarget.classList.toggle("text-muted", !problem)
  }
}
