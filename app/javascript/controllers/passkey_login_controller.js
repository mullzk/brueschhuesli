import { Controller } from "@hotwired/stimulus"
import { passkeysSupported } from "passkeys_supported"

const GENERIC_FAILURE = "Die Anmeldung mit Passkey ist fehlgeschlagen."
const SILENT_FAILURES = ["NotAllowedError", "AbortError"]
const FASTEST_HUMAN_CANCEL_MS = 500

class LoginRejected extends Error {}

export default class extends Controller {
  static targets = ["button", "message"]
  static values = { optionsUrl: String, url: String }

  connect() {
    this.buttonTarget.hidden = !passkeysSupported()
    if (!this.buttonTarget.hidden) this.offerAutofill()
  }

  disconnect() {
    this.pendingRequest?.abort()
  }

  async offerAutofill() {
    const signal = this.replacePendingRequest()
    const credential = await this.waitForAutofill(signal)
    if (!credential) return

    try {
      await this.logIn(credential, signal)
    } catch (error) {
      this.recoverFrom(error, signal)
    }
  }

  async logInWithButton() {
    const signal = this.replacePendingRequest()
    this.messageTarget.textContent = ""
    this.buttonTarget.disabled = true
    try {
      const publicKey = await this.fetchOptions(signal)
      const credential = await navigator.credentials.get({ publicKey, signal })
      await this.logIn(credential, signal)
    } catch (error) {
      this.recoverFrom(error, signal)
    } finally {
      this.buttonTarget.disabled = false
    }
  }

  // Nobody asked for the autofill yet, so its failures stay silent.
  async waitForAutofill(signal) {
    let offeredAt = Infinity
    try {
      if (!(await PublicKeyCredential.isConditionalMediationAvailable?.()))
        return null

      const publicKey = await this.fetchOptions(signal)
      offeredAt = performance.now()
      return await navigator.credentials.get({
        publicKey,
        signal,
        mediation: "conditional",
      })
    } catch (error) {
      // A browser that refuses on its own does so at once and with the same
      // error as a user who cancels; retrying then would loop endlessly.
      const cancelledByUser =
        SILENT_FAILURES.includes(error.name) &&
        performance.now() - offeredAt > FASTEST_HUMAN_CANCEL_MS
      if (cancelledByUser && !signal.aborted) this.offerAutofill()
      return null
    }
  }

  replacePendingRequest() {
    this.pendingRequest?.abort()
    this.pendingRequest = new AbortController()
    return this.pendingRequest.signal
  }

  async fetchOptions(signal) {
    const response = await fetch(this.optionsUrlValue, {
      headers: { Accept: "application/json" },
      signal,
    })
    if (!response.ok) throw new LoginRejected()
    return PublicKeyCredential.parseRequestOptionsFromJSON(
      await response.json(),
    )
  }

  async logIn(credential, signal) {
    const response = await fetch(this.urlValue, {
      method: "POST",
      headers: {
        Accept: "application/json",
        "Content-Type": "application/json",
        "X-CSRF-Token":
          document.querySelector("meta[name=csrf-token]")?.content ?? "",
      },
      body: JSON.stringify({ credential: credential.toJSON() }),
      signal,
    })
    const answer = await response.json()
    if (response.status === 404) await this.withdrawFromDevice(credential)
    if (!response.ok) throw new LoginRejected(answer.error)

    window.location.assign(answer.redirect)
  }

  async withdrawFromDevice(credential) {
    // The server uses its host name as relying party id.
    const unknownCredential = {
      rpId: window.location.hostname,
      credentialId: credential.id,
    }
    await PublicKeyCredential.signalUnknownCredential?.(
      unknownCredential,
    ).catch(() => {})
  }

  recoverFrom(error, signal) {
    if (signal.aborted) return

    this.messageTarget.textContent = this.failureMessage(error)
    this.offerAutofill()
  }

  failureMessage(error) {
    if (SILENT_FAILURES.includes(error.name)) return ""
    return error instanceof LoginRejected && error.message
      ? error.message
      : GENERIC_FAILURE
  }
}
