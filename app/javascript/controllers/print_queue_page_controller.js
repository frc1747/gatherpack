import { Controller } from "@hotwired/stimulus"

// The Print button on the filament report: prints the page.
export default class extends Controller {
  print() {
    window.print()
  }
}
