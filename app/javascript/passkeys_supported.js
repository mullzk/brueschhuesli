export function passkeysSupported() {
  const api = window.PublicKeyCredential
  return (
    typeof api?.parseCreationOptionsFromJSON === "function" &&
    typeof api?.parseRequestOptionsFromJSON === "function"
  )
}
