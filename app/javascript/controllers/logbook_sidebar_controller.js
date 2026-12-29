import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["header", "sidebar"]

  connect() {
    this.headerObserver = new ResizeObserver(() => this.publishHeaderHeight())
    this.headerObserver.observe(this.headerTarget)
  }

  disconnect() {
    this.headerObserver.disconnect()
  }

  open() {
    this.sidebarTarget.hidden = false
    // biome-ignore lint/suspicious/noDocumentCookie: Safari and Firefox long lacked the Cookie Store API
    document.cookie = "logbook_seen=; path=/; max-age=0; samesite=lax"
    if (!this.staysInView()) this.sidebarTarget.scrollIntoView()
  }

  close(event) {
    if (event.detail.success) this.sidebarTarget.hidden = true
  }

  staysInView() {
    return getComputedStyle(this.sidebarTarget).position === "sticky"
  }

  publishHeaderHeight() {
    document.documentElement.style.setProperty(
      "--header-height",
      `${this.headerTarget.offsetHeight}px`,
    )
  }
}
