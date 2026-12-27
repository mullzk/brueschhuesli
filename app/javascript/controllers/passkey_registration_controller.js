import { Controller } from "@hotwired/stimulus"
import { passkeysSupported } from "passkeys_supported"

const GENERIC_FAILURE = "Der Passkey konnte nicht registriert werden."
const FAILURES_BY_NAME = {
  NotAllowedError: "",
  InvalidStateError: "Auf diesem Gerät ist bereits ein Passkey gespeichert.",
}

class RegistrationRejected extends Error {}

export default class extends Controller {
  static targets = ["button", "message"]
  static values = { optionsUrl: String, url: String, redirectUrl: String }

  connect() {
    this.element.hidden = !passkeysSupported()
  }

  async register() {
    this.messageTarget.textContent = ""
    this.buttonTarget.disabled = true
    try {
      const credential = await navigator.credentials.create({
        publicKey: await this.fetchOptions(),
      })
      await this.save(credential)
      this.leave()
    } catch (error) {
      this.messageTarget.textContent = this.failureMessage(error)
      this.buttonTarget.disabled = false
    }
  }

  leave() {
    if (this.hasRedirectUrlValue) {
      window.location.assign(this.redirectUrlValue)
    } else {
      window.location.reload()
    }
  }

  async fetchOptions() {
    const response = await fetch(this.optionsUrlValue, {
      headers: { Accept: "application/json" },
    })
    return PublicKeyCredential.parseCreationOptionsFromJSON(
      await response.json(),
    )
  }

  async save(credential) {
    const response = await fetch(this.urlValue, {
      method: "POST",
      headers: {
        Accept: "application/json",
        "Content-Type": "application/json",
        "X-CSRF-Token":
          document.querySelector("meta[name=csrf-token]")?.content ?? "",
      },
      body: JSON.stringify({ credential: credential.toJSON() }),
    })
    if (!response.ok)
      throw new RegistrationRejected((await response.json()).error)
  }

  failureMessage(error) {
    if (error instanceof RegistrationRejected)
      return error.message || GENERIC_FAILURE
    return FAILURES_BY_NAME[error.name] ?? GENERIC_FAILURE
  }
}
