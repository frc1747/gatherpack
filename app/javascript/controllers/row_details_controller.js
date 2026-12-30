import { Controller } from "@hotwired/stimulus"

// Opens a table row's details in a row of their own below it, which sorts
// and hides with it (table_filter_controller.js). On the table or anything
// around it:
//
//   <tr>…<td><button type="button" class="btn btn-sm btn-outline-secondary" data-action="row-details#toggle"
//     aria-expanded="false" aria-controls="details_1" aria-label="Details of Bracket">
//     <i class="fa-solid fa-chevron-right"></i></button></td></tr>
//   <tr id="details_1" class="d-none" data-row-details><td colspan="6">…</td></tr>
export default class extends Controller {
  toggle(event) {
    const button = event.currentTarget
    const open = button.getAttribute("aria-expanded") !== "true"
    document.getElementById(button.getAttribute("aria-controls")).classList.toggle("d-none", !open)
    button.setAttribute("aria-expanded", open)
  }
}
