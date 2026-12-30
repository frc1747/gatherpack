import { Controller } from "@hotwired/stimulus"

// Sorting and filtering the tables inside this element by their columns
// (attached with the Columns chooser). Clicking a heading's name sorts each
// table body by that column; again reverses. Clicking another heading sorts
// by it first and keeps the earlier ones as tie-breakers, most recent first
// (at most three; a tie-breaker clicked moves to the front with its
// direction). Tie-breakers show a small 2 or 3 by their arrow, and while two
// or more columns sort, "Sorted by A, then B" and Clear sort (back to the
// loaded order) sit after Clear filters. A funnel beside the name lists
// the column's values with counts across every table here; ticking some
// shows only rows with any of them, and filters on several columns combine.
// Over 12 values, a search box narrows the list. "Clear filters" sits beside
// Columns while any filter is on.
// The page's URL holds both: each sort or filter change writes them into it
// (history.replaceState, no new history entry) in the carried form below,
// and connect() reads them back, so a reload, Back or a copied link opens
// the table as it was left. Keys no heading on the page has, values no row
// has and sort keys past the third are skipped and taken out of the URL, so
// it always holds what the screen shows. On a page with several such tables,
// ticking a value or Clear filters changes only that table's own columns,
// and the sort last changed (or cleared) is the one kept; a heading two
// tables share filters both after a reload. A hidden column (Columns) keeps
// sorting and filtering. Here without a table (an empty list), carried links
// take along what the page's URL holds.
// A cell's value: its data-filter-value, else its text; it sorts by its
// data-sort-value, else that value (numbers and dates compared as such);
// rows that tie on every sorted column keep their order from when the page
// loaded.
// Headings with no text or marked data-table-filter-skip, and columns whose
// cells hold form fields, get neither. Inside data-table-filter="off" nothing
// is added. Rows with a different cell count from the headings (separators)
// are never hidden and stay in place; the rows between two sort on their own.
// A row marked data-row-details (row_details_controller.js) belongs to the
// one above it: it moves and hides with it.
// A hidden row's fields are disabled, so a form around the table leaves them
// out; footer rows (totals of every row) hide while any filter is on.
// A link or button in here marked data-table-filter-carry takes the filters
// and sort along when clicked, so the server can give the same rows
// (TableFilterParams applies them; it mirrors the matching and sorting
// here, so change both together): tf[<key>]=<value> for one ticked value,
// tf[<key>][]=<value> for each of several, then tf_sort=<key>,<key> and
// tf_dir=asc,desc (one direction per key, first sort first). <key> is the
// heading's data-column-key, else its text; in tf_sort, its % is written
// %25 and its commas %2C.
// A link gets them in its URL; a button, as hidden fields in its form. A
// form marked data-table-filter-carry (a filter bar's) gets them on submit,
// and a marked link or button outside these tables when clicked, from the
// page's URL. data-table-filter-carry="page" (a filter bar's pills, which
// open the whole page again) takes the page's URL wherever it is.
const SEARCH_AFTER = 12
const MAX_SORTS = 3
const FIELDS = "input:not([type=hidden]), select, textarea"
const CONTROLS = "a, button, .dropdown, " + FIELDS
const CARRIED = /^tf(\[|_sort$|_dir$)/

const MAX_PIECES = 20 // of tf_sort and tf_dir read, as TableFilterParams

// A key in the tf_sort list: % then , escaped, so a comma in it stays put.
function escapeKey(key) {
  return key.replace(/%/g, "%25").replace(/,/g, "%2C")
}

function unescapeKey(key) {
  return key.replace(/%2C|%25/g, (escaped) => (escaped === "%2C" ? "," : "%"))
}

function pieces(list) {
  return list ? list.split(",").slice(0, MAX_PIECES) : []
}

// The row of details below a row, if it has one.
function detailsOf(row) {
  const next = row.nextElementSibling
  return next?.matches("[data-row-details]") ? next : null
}

// The heading key in tf[<key>] or tf[<key>][], else null.
function filterKey(name) {
  if (!name.startsWith("tf[")) return null
  if (name.endsWith("][]")) return name.slice(3, -3)
  return name.endsWith("]") ? name.slice(3, -1) : null
}

// Puts the carried params on a link's URL, or as hidden fields in a form
// (replacing any carried before).
function carryInto(target, pairs) {
  if (target.matches("a[href]")) {
    const url = new URL(target.getAttribute("href"), window.location.href)
    for (const name of [ ...url.searchParams.keys() ]) if (CARRIED.test(name)) url.searchParams.delete(name)
    for (const [ name, value ] of pairs) url.searchParams.append(name, value)
    target.setAttribute("href", url.origin === window.location.origin ? url.pathname + url.search + url.hash : url.href)
    return
  }
  const form = target.matches("form") ? target : target.form || target.closest("form")
  if (!form) return
  for (const field of [ ...form.elements ]) {
    if (field.hasAttribute("data-table-filter-carried") || (field.type === "hidden" && CARRIED.test(field.name))) field.remove()
  }
  for (const [ name, value ] of pairs) {
    const field = document.createElement("input")
    field.type = "hidden"
    field.name = name
    field.value = value
    field.setAttribute("data-table-filter-carried", "")
    form.append(field)
  }
}

function pageParams() {
  return [ ...new URLSearchParams(window.location.search) ].filter(([ name ]) => CARRIED.test(name))
}

// The table-filter controllers on the page that have tables.
const connected = new Set()
let tidying = false

// Turbo is showing a cached copy while the page itself loads.
function previewing() {
  return document.documentElement.hasAttribute("data-turbo-preview")
}

// Once every table on the page has connected, takes out of the page's URL
// the filters and sorts none of them applied. Left alone with no tables,
// and while Turbo shows a cached copy (the URL is the coming page's).
function tidyPageUrl() {
  tidying = false
  if (previewing()) return
  const controllers = [ ...connected ].filter((controller) => controller.element.isConnected)
  if (controllers.length === 0) return
  const has = (key) => controllers.some((controller) => controller.columns.has(key))
  const url = new URL(window.location.href)
  const kept = new Map() // key -> values, in the URL's order
  for (const [ name, value ] of [ ...url.searchParams ]) {
    const key = filterKey(name)
    if (key === null) continue
    url.searchParams.delete(name)
    if (!controllers.some((controller) => controller.columns.get(key)?.counts.has(clean(value)))) continue
    const values = kept.get(key) || new Set()
    values.add(clean(value))
    kept.set(key, values)
  }
  for (const [ key, values ] of kept) {
    if (values.size === 1) url.searchParams.append(`tf[${key}]`, [ ...values ][0])
    else for (const value of values) url.searchParams.append(`tf[${key}][]`, value)
  }
  const dirs = pieces(url.searchParams.get("tf_dir"))
  const sorts = []
  pieces(url.searchParams.get("tf_sort")).forEach((escaped, index) => {
    const key = unescapeKey(escaped)
    if (sorts.length < MAX_SORTS && has(key) && !sorts.some((sort) => sort.key === key)) sorts.push({ key, dir: dirs[index] === "desc" ? "desc" : "asc" })
  })
  url.searchParams.delete("tf_sort")
  url.searchParams.delete("tf_dir")
  if (sorts.length > 0) {
    url.searchParams.append("tf_sort", sorts.map(({ key }) => escapeKey(key)).join(","))
    url.searchParams.append("tf_dir", sorts.map(({ dir }) => dir).join(","))
  }
  replaceUrl(url)
}

// Turbo's state for the entry stays.
function replaceUrl(url) {
  const path = url.pathname + url.search + url.hash
  if (path === window.location.pathname + window.location.search + window.location.hash) return
  window.history.replaceState(window.history.state, "", path)
}

// Marked forms anywhere, marked links and buttons outside these tables, and
// page-wide ones (="page") anywhere carry what the page's URL holds.
// Capturing runs before Turbo reads the form or link.
function carryFromPage(event) {
  const target = event.target.closest?.("[data-table-filter-carry]")
  if (!target) return
  if (event.type === "submit") {
    if (target === event.target && (target.getAttribute("method") || "get").toLowerCase() === "get") carryInto(target, pageParams())
  } else if (!target.matches("form") && (pageWide(target) || !target.closest("[data-controller~='table-filter']"))) {
    carryInto(target, pageParams())
  }
}

function pageWide(target) {
  return target.getAttribute("data-table-filter-carry") === "page"
}
document.addEventListener("submit", carryFromPage, true)
document.addEventListener("click", carryFromPage, true)
document.addEventListener("auxclick", carryFromPage, true)

// As the Columns chooser reads it: the labelled element's text, else the
// heading's text without the funnel menu or the sort arrow.
function headingText(cell) {
  const label = cell.querySelector("[data-column-chooser-label]")
  if (label) return label.textContent.trim()
  return [ ...cell.childNodes ]
    .filter((node) => !(node.nodeType === Node.ELEMENT_NODE && node.matches("[data-table-filter-menu], [data-table-filter-arrow]")))
    .map((node) => node.textContent).join("").trim()
}

function clean(value) {
  return value.replace(/\s+/g, " ").trim()
}

function cellValue(cell) {
  return clean(cell.dataset.filterValue ?? cell.textContent)
}

function sortKey(cell) {
  const text = (cell.dataset.sortValue ?? cellValue(cell)).trim()
  const number = text.replace(/[$,\s]/g, "")
  if (number !== "" && !isNaN(number)) return { number: Number(number), text }
  if (/^\d{4}-\d{2}-\d{2}/.test(text) && !isNaN(Date.parse(text))) return { number: Date.parse(text), text }
  return { text }
}

// Blanks last; numbers (and dates) before text and by size.
function compare(a, b) {
  if ((a.text === "") !== (b.text === "")) return a.text === "" ? 1 : -1
  if (a.number !== undefined && b.number !== undefined) return a.number - b.number
  if ((a.number !== undefined) !== (b.number !== undefined)) return a.number !== undefined ? -1 : 1
  return a.text.localeCompare(b.text, undefined, { numeric: true, sensitivity: "base" })
}

export default class extends Controller {
  connect() {
    if (this.element.closest("[data-table-filter='off']")) return
    this.carry = this.carry.bind(this)
    this.element.addEventListener("click", this.carry)
    this.element.addEventListener("auxclick", this.carry)
    this.tables = [ ...this.element.querySelectorAll("table") ]
      .filter((table) => !table.closest("[data-table-filter='off']") && table.tHead?.rows[0])
    if (this.tables.length === 0) return

    // A copy Turbo cached keeps the old controls, arrows' aria-sort and row
    // order; start again from the markup and the order rows were loaded in.
    this.element.querySelectorAll("[data-table-filter-menu], [data-table-filter-arrow], [data-table-filter-clear], [data-table-filter-sorted]").forEach((node) => node.remove())
    this.element.querySelectorAll("th[aria-sort]").forEach((heading) => heading.removeAttribute("aria-sort"))
    this.anchor = this.tables[0].closest(".table-responsive") || this.tables[0]
    if (this.anchor.previousElementSibling?.matches("[data-table-filter-clear]")) this.anchor.previousElementSibling.remove()
    for (const row of [ ...this.bodyRows(), ...this.footRows() ]) this.show(row, true)
    // Each row's place as loaded, to break sort ties (as TableFilterParams
    // does), stamped on the row so a cached copy keeps it.
    this.bodyRows().forEach((row, index) => { row.dataset.tfPos ??= index })
    this.positions = new Map(this.bodyRows().map((row) => [ row, Number(row.dataset.tfPos) ]))
    // The Columns chooser may connect after this; then the controls move beside it.
    this.placeBesideChooser = () => { if (this.clearLink?.isConnected) this.placeClearLink() }
    this.element.addEventListener("column-chooser:placed", this.placeBesideChooser)

    this.filters = new Map() // heading text -> Set of ticked values
    this.sorts = [] // { text, ascending }, the first decides first
    this.columns = this.findColumns()
    for (const [ text, column ] of this.columns) column.headings.forEach((heading) => this.decorate(heading, text, column))
    this.restore()
    connected.add(this)
    if (!tidying && !previewing()) {
      tidying = true
      queueMicrotask(tidyPageUrl)
    }
  }

  disconnect() {
    connected.delete(this)
    this.clearLink?.remove()
    this.sortNote?.remove()
    this.element.removeEventListener("click", this.carry)
    this.element.removeEventListener("auxclick", this.carry)
    this.element.removeEventListener("column-chooser:placed", this.placeBesideChooser)
  }

  // Runs before Turbo or the browser reads the link's URL or the form.
  carry(event) {
    const target = event.target.closest("[data-table-filter-carry]")
    if (!target || target.matches("form") || pageWide(target) || target.closest("[data-controller~='table-filter']") !== this.element) return
    carryInto(target, this.carriedParams())
  }

  // With no table here, what the page's URL holds.
  carriedParams() {
    if (!this.columns) return pageParams()
    return [ ...this.filterParams([ ...this.filters.keys() ]), ...this.sortParams() ]
  }

  filterParams(texts) {
    const pairs = []
    for (const text of texts) {
      const ticked = this.filters.get(text)
      if (!ticked) continue
      const key = this.columns.get(text).key
      if (ticked.size === 1) pairs.push([ `tf[${key}]`, [ ...ticked ][0] ])
      else for (const value of ticked) pairs.push([ `tf[${key}][]`, value ])
    }
    return pairs
  }

  sortParams() {
    if (this.sorts.length === 0) return []
    return [ [ "tf_sort", this.sorts.map(({ text }) => escapeKey(this.columns.get(text).key)).join(",") ],
      [ "tf_dir", this.sorts.map(({ ascending }) => (ascending ? "asc" : "desc")).join(",") ] ]
  }

  // private

  // The filters and sort the page's URL holds, as TableFilterParams reads
  // them: up to three sort keys this table has, each once.
  restore() {
    const params = new URLSearchParams(window.location.search)
    for (const [ name, value ] of params) {
      const key = filterKey(name)
      const column = key !== null && this.columns.get(key)
      if (!column || !column.counts.has(clean(value))) continue
      const ticked = this.filters.get(key) || new Set()
      ticked.add(clean(value))
      this.filters.set(key, ticked)
    }
    const dirs = pieces(params.get("tf_dir"))
    pieces(params.get("tf_sort")).forEach((escaped, index) => {
      const key = unescapeKey(escaped)
      if (this.sorts.length === MAX_SORTS || !this.columns.has(key) || this.sorts.some(({ text }) => text === key)) return
      this.sorts.push({ text: key, ascending: dirs[index] !== "desc" })
    })
    if (this.filters.size > 0) this.apply()
    // Unsorted too, so a cached copy's rows go back to the loaded order.
    this.order()
  }

  // Writes the given columns' filters into the page's URL, leaving the
  // rest of it (other columns, the sort) as it is.
  recordFilters(texts) {
    const url = new URL(window.location.href)
    const keys = new Set(texts.map((text) => this.columns.get(text).key))
    for (const name of [ ...url.searchParams.keys() ]) if (keys.has(filterKey(name))) url.searchParams.delete(name)
    for (const [ name, value ] of this.filterParams(texts)) url.searchParams.append(name, value)
    replaceUrl(url)
  }

  // Writes this table's sort into the page's URL, in place of any there.
  recordSort() {
    const url = new URL(window.location.href)
    url.searchParams.delete("tf_sort")
    url.searchParams.delete("tf_dir")
    for (const [ name, value ] of this.sortParams()) url.searchParams.append(name, value)
    replaceUrl(url)
  }

  bodyRows(table) {
    return (table ? [ table ] : this.tables).flatMap((t) => [ ...t.tBodies ].flatMap((body) => [ ...body.rows ]))
  }

  footRows() {
    return this.tables.flatMap((table) => [ ...(table.tFoot?.rows || []) ])
  }

  // Columns by key: a heading's data-column-key, else its text, so two
  // headings that read the same but carry different keys stay apart. Each has
  // its headings, its cell index in each table, its values with counts (blank
  // as ""), the label people see and the key carried for it.
  findColumns() {
    const columns = new Map()
    for (const table of this.tables) {
      const headings = [ ...table.tHead.rows[0].cells ]
      headings.forEach((heading, index) => {
        const text = headingText(heading)
        if (text === "" || heading.hasAttribute("data-table-filter-skip")) return
        const id = heading.dataset.columnKey || text
        const column = columns.get(id) || { headings: [], indexes: new Map(), counts: new Map(), fields: false, label: text, key: id }
        columns.set(id, column)
        column.headings.push(heading)
        column.indexes.set(table, index)
        for (const row of this.bodyRows(table)) {
          if (row.cells.length !== headings.length) continue
          const cell = row.cells[index]
          if (cell.querySelector(FIELDS)) column.fields = true
          const value = cellValue(cell)
          column.counts.set(value, (column.counts.get(value) || 0) + 1)
        }
      })
    }
    for (const [ id, column ] of columns) if (column.fields) columns.delete(id)
    return columns
  }

  // The heading's name becomes the sort target: its labelled element, else a
  // span around its text when that holds the whole name. A heading whose name
  // shares the cell with a link or button sorts on a click anywhere in it
  // outside those, so the Columns chooser still reads its full text.
  decorate(heading, text, column) {
    let label = heading.querySelector("[data-column-chooser-label]")
    if (!label) {
      const nodes = [ ...heading.childNodes ].filter((node) => !(node.nodeType === Node.ELEMENT_NODE && node.matches(CONTROLS)))
      const wrapped = nodes.map((node) => node.textContent).join("").trim()
      if (wrapped !== "" && wrapped === heading.textContent.trim()) {
        label = document.createElement("span")
        label.setAttribute("data-column-chooser-label", "")
        label.setAttribute("data-table-filter-label", "")
        heading.prepend(label)
        label.append(...nodes)
      }
    }
    const target = label || heading
    target.tabIndex = 0
    if (label) label.setAttribute("role", "button")
    target.onclick = (event) => {
      if (!label && event.target.closest(CONTROLS)) return
      this.sort(text)
    }
    target.onkeydown = (event) => {
      if ((event.key !== "Enter" && event.key !== " ") || event.target !== target) return
      event.preventDefault()
      this.sort(text)
    }
    // Icons are redrawn, not restyled: Font Awesome swaps each <i> for an <svg>.
    const arrow = document.createElement("span")
    arrow.className = "ms-1"
    arrow.setAttribute("data-table-filter-arrow", "")
    arrow.setAttribute("aria-hidden", "true")
    if (label) label.after(arrow)
    else heading.append(arrow)
    arrow.after(this.buildMenu(text, column))
  }

  buildMenu(text, column) {
    const wrapper = document.createElement("div")
    wrapper.className = "dropdown d-inline no-print"
    wrapper.setAttribute("data-table-filter-menu", column.label)

    const button = document.createElement("button")
    button.type = "button"
    // The heading's own colour: dimmed while off, full while it filters.
    button.className = "btn btn-link btn-sm p-0 ms-1 text-reset opacity-50"
    button.setAttribute("data-bs-toggle", "dropdown")
    button.setAttribute("data-bs-auto-close", "outside")
    // Fixed, so a scrolling table wrapper doesn't clip the open menu.
    button.setAttribute("data-bs-popper-config", '{"strategy":"fixed"}')
    button.setAttribute("aria-expanded", "false")
    button.setAttribute("aria-label", `Filter ${column.label}`)
    button.innerHTML = '<i class="fa-solid fa-filter"></i>'

    const menu = document.createElement("div")
    menu.className = "dropdown-menu p-2 small fw-normal text-start"
    const key = (value) => sortKey({ dataset: { sortValue: value } })
    const values = [ ...column.counts.keys() ].sort((a, b) => compare(key(a), key(b)))
    const items = values.map((value) => {
      const item = document.createElement("label")
      item.className = "d-block text-nowrap"
      const box = document.createElement("input")
      box.type = "checkbox"
      box.className = "form-check-input me-1"
      box.value = value
      box.setAttribute("data-table-filter-tick", column.label)
      box.setAttribute("data-table-filter-column", text)
      box.addEventListener("change", () => this.tick(text, value, box.checked))
      const count = document.createElement("span")
      count.className = "text-body-secondary"
      count.textContent = `(${column.counts.get(value)})`
      item.append(box, `${value === "" ? "(blank)" : value} `, count)
      return item
    })
    if (values.length > SEARCH_AFTER) {
      const search = document.createElement("input")
      search.type = "search"
      search.className = "form-control form-control-sm mb-2"
      search.placeholder = "Search…"
      search.setAttribute("aria-label", `Search ${column.label}`)
      search.addEventListener("input", () => {
        const query = search.value.trim().toLowerCase()
        items.forEach((item) => item.classList.toggle("d-none", query !== "" && !item.textContent.toLowerCase().includes(query)))
      })
      menu.append(search)
    }
    menu.append(...items)
    wrapper.append(button, menu)
    return wrapper
  }

  tick(text, value, checked) {
    const ticked = this.filters.get(text) || new Set()
    if (checked) ticked.add(value)
    else ticked.delete(value)
    if (ticked.size === 0) this.filters.delete(text)
    else this.filters.set(text, ticked)
    this.apply()
    this.recordFilters([ text ])
  }

  clear() {
    const cleared = [ ...this.filters.keys() ]
    this.filters.clear()
    this.apply()
    this.recordFilters(cleared)
  }

  apply() {
    // Every menu for the column (one per table) shows the same ticks.
    for (const box of this.element.querySelectorAll("[data-table-filter-tick]")) {
      box.checked = this.filters.get(box.dataset.tableFilterColumn)?.has(box.value) || false
    }
    for (const [ text, column ] of this.columns) {
      for (const heading of column.headings) {
        const button = heading.querySelector("[data-table-filter-menu] > button")
        button.classList.toggle("opacity-50", !this.filters.has(text))
      }
    }
    for (const table of this.tables) {
      const width = table.tHead.rows[0].cells.length
      for (const row of this.bodyRows(table)) {
        if (row.cells.length !== width) continue
        const shown = [ ...this.filters ].every(([ text, ticked ]) => {
          const index = this.columns.get(text).indexes.get(table)
          return index === undefined || ticked.has(cellValue(row.cells[index]))
        })
        this.show(row, shown)
        const details = detailsOf(row)
        if (details) this.show(details, shown)
      }
    }
    for (const row of this.footRows()) this.show(row, this.filters.size === 0)
    this.placeClearLink()
    this.clearLink.hidden = this.filters.size === 0
  }

  // Fields the filter disabled are marked, so ones disabled before stay so.
  show(row, shown) {
    row.hidden = !shown
    row.classList.toggle("table-filter-hidden", !shown)
    for (const field of row.querySelectorAll("input, select, textarea, button")) {
      if (shown && field.hasAttribute("data-table-filter-disabled")) {
        field.disabled = false
        field.removeAttribute("data-table-filter-disabled")
      } else if (!shown && !field.disabled) {
        field.disabled = true
        field.setAttribute("data-table-filter-disabled", "")
      }
    }
  }

  sort(text) {
    const at = this.sorts.findIndex((sorted) => sorted.text === text)
    if (at === 0) this.sorts[0].ascending = !this.sorts[0].ascending
    else if (at > 0) this.sorts.unshift(...this.sorts.splice(at, 1))
    else this.sorts = [ { text, ascending: true }, ...this.sorts ].slice(0, MAX_SORTS)
    this.order()
    this.recordSort()
  }

  clearSort() {
    this.sorts = []
    this.order()
    this.recordSort()
  }

  // Each table by the sorted columns it has, then the loaded order.
  order() {
    for (const table of this.tables) {
      const keys = this.sorts.map(({ text, ascending }) => ({ index: this.columns.get(text).indexes.get(table), direction: ascending ? 1 : -1 }))
        .filter(({ index }) => index !== undefined)
      const width = table.tHead.rows[0].cells.length
      const byKeys = (a, b) => {
        for (const { index, direction } of keys) {
          const result = direction * compare(sortKey(a.cells[index]), sortKey(b.cells[index]))
          if (result) return result
        }
        return this.positions.get(a) - this.positions.get(b)
      }
      for (const body of table.tBodies) {
        const order = []
        const details = new Map([ ...body.rows ].map((row) => [ row, detailsOf(row) ]))
        let block = []
        const flush = () => {
          block.sort(byKeys)
          order.push(...block.flatMap((row) => [ row, details.get(row) ].filter(Boolean)))
          block = []
        }
        for (const row of body.rows) {
          if (row.cells.length === width) block.push(row)
          else if (row.matches("[data-row-details]")) continue
          else { flush(); order.push(row) }
        }
        flush()
        body.append(...order)
      }
    }
    for (const [ name, column ] of this.columns) {
      const at = this.sorts.findIndex((sorted) => sorted.text === name)
      for (const heading of column.headings) {
        const arrow = heading.querySelector("[data-table-filter-arrow]")
        arrow.innerHTML = at === -1 ? "" : `<i class="fa-solid fa-arrow-${this.sorts[at].ascending ? "up" : "down"}"></i>`
        if (at > 0) {
          const place = document.createElement("sup")
          place.textContent = at + 1
          arrow.append(place)
        }
        if (at === 0) heading.setAttribute("aria-sort", this.sorts[0].ascending ? "ascending" : "descending")
        else heading.removeAttribute("aria-sort")
      }
    }
    // Placed only once two columns sort, so a one-column sort adds nothing.
    if (this.sorts.length > 1) this.placeClearLink()
    if (!this.sortNote) return
    this.sortNote.hidden = this.sorts.length < 2
    this.sortNote.querySelector("[data-table-filter-sort-line]").textContent =
      "Sorted by " + this.sorts.map(({ text }) => this.columns.get(text).label).join(", then ")
  }

  // Clear filters right after the Columns dropdown, then the sort line: in
  // the filter bar's slot, or in the row the chooser puts above the table;
  // else in a row of their own there, moved beside the chooser once it's
  // there. Each starts hidden.
  placeClearLink() {
    const chooser = this.chooserMenu()
    if (this.clearLink?.isConnected) {
      const row = this.clearLink.parentElement
      if (chooser && row.matches("div[data-table-filter-clear]")) {
        this.placeBeside(chooser)
        row.remove()
      }
      return
    }
    const link = this.clearLink = document.createElement("a")
    link.hidden = true
    link.href = "#"
    link.className = "ms-2 align-self-center text-nowrap no-print"
    link.textContent = "Clear filters"
    link.setAttribute("role", "button")
    link.setAttribute("data-table-filter-clear", "")
    link.addEventListener("click", (event) => {
      event.preventDefault()
      this.clear()
    })

    const note = this.sortNote = document.createElement("span")
    note.className = "ms-2 align-self-center no-print"
    note.hidden = true
    note.setAttribute("data-table-filter-sorted", "")
    const line = document.createElement("span")
    line.setAttribute("data-table-filter-sort-line", "")
    const clearSort = document.createElement("a")
    clearSort.href = "#"
    clearSort.className = "ms-2 text-nowrap"
    clearSort.textContent = "Clear sort"
    clearSort.setAttribute("role", "button")
    clearSort.addEventListener("click", (event) => {
      event.preventDefault()
      this.clearSort()
    })
    note.append(line, clearSort)

    if (chooser) {
      this.placeBeside(chooser)
    } else {
      const row = document.createElement("div")
      row.className = "d-flex flex-wrap justify-content-end mb-2 no-print"
      row.setAttribute("data-table-filter-clear", "")
      row.append(link, note)
      this.anchor.before(row)
    }
  }

  chooserMenu() {
    const above = this.anchor.previousElementSibling
    return this.element.querySelector("[data-column-chooser-target=slot] [data-column-chooser-menu]") ||
      (above?.matches("[data-column-chooser-menu]") && above.querySelector(".dropdown"))
  }

  placeBeside(chooser) {
    chooser.after(this.clearLink, this.sortNote)
    // A long sort line wraps under the chooser rather than widening the page.
    chooser.closest(".d-flex")?.classList.add("flex-wrap")
  }
}
