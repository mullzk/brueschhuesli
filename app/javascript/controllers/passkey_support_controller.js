import { Controller } from "@hotwired/stimulus"
import { passkeysSupported } from "passkeys_supported"

export default class extends Controller {
  connect() {
    this.element.hidden = !passkeysSupported()
  }
}
