import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["token"]

  connect() {
    const token = decodeURIComponent(window.location.hash.slice(1))
    if (token === "") return

    // Dropping the fragment keeps the token out of the browser history and
    // stops a re-rendered page (wrong token) from submitting again.
    history.replaceState(
      history.state,
      "",
      window.location.pathname + window.location.search,
    )
    this.tokenTarget.value = token
    this.element.requestSubmit()
  }
}
