import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [ "stamp", "submit", "notice" ]
  static values = { stamp: String }

  connect() {
    this.stampTarget.value = this.stampValue
    this.submitTarget.disabled = false
    this.noticeTarget.hidden = true
  }
}
