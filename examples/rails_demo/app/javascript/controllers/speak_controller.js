import { Controller } from "@hotwired/stimulus"

// Plays the synthesized WAV on the page instead of navigating to it.
export default class extends Controller {
  static targets = ["audio", "error"]

  async play(event) {
    event.preventDefault()
    const url = `${this.element.action}?${new URLSearchParams(new FormData(this.element))}`
    this.errorTarget.textContent = ""
    const response = await fetch(url)
    if (!response.ok) {
      this.errorTarget.textContent = await response.text()
      return
    }
    this.audioTarget.src = URL.createObjectURL(await response.blob())
    this.audioTarget.play()
  }
}
