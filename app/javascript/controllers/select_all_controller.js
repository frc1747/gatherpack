import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="select-all": a checkbox (the all target)
// that ticks or clears every item checkbox.
//
// Items may be grouped: an item with data-select-all-group="<key>" belongs to
// the group target carrying the same data-select-all-group, which ticks or
// clears just those items (select-all#toggleGroup).
//
// sync() (an item's change action) makes the all box and every group box
// follow their items: ticked when every one is ticked, indeterminate when
// some are, clear when none are.
//
// Disabled items (such as those in rows the table filter hides) are left
// alone and left out of the counts; the boxes follow again when an item is
// enabled or disabled.
export default class extends Controller {
  static targets = ["all", "group", "item"]

  connect() {
    this.observer = new MutationObserver(() => this.sync())
    this.observer.observe(this.element, { subtree: true, attributeFilter: ["disabled"] })
    this.sync()
  }

  disconnect() {
    this.observer.disconnect()
  }

  toggle() {
    this.enabledItems().forEach((item) => { item.checked = this.allTarget.checked })
    this.sync()
  }

  toggleGroup(event) {
    const box = event.target
    this.itemsIn(box.dataset.selectAllGroup).forEach((item) => { item.checked = box.checked })
    this.sync()
  }

  sync() {
    this.groupTargets.forEach((box) => this.follow(box, this.itemsIn(box.dataset.selectAllGroup)))
    if (this.hasAllTarget) this.follow(this.allTarget, this.enabledItems())
  }

  enabledItems() {
    return this.itemTargets.filter((item) => !item.disabled)
  }

  itemsIn(key) {
    return this.enabledItems().filter((item) => item.dataset.selectAllGroup === key)
  }

  follow(box, items) {
    const ticked = items.filter((item) => item.checked).length
    box.checked = items.length > 0 && ticked === items.length
    box.indeterminate = ticked > 0 && ticked < items.length
  }
}
