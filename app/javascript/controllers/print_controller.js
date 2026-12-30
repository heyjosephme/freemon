import { Controller } from "@hotwired/stimulus"

// The 印刷 button: the browser's own print, nothing else. The button is
// rendered hidden and shown here, so without JavaScript there is no button
// that does nothing (the browser's menu prints the page all the same).
export default class extends Controller {
  connect() {
    this.element.hidden = false
  }

  print() {
    window.print()
  }
}
