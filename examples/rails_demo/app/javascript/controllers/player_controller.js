import { Controller } from "@hotwired/stimulus"

// Clicking a word seeks the upload's <audio> player to it.
export default class extends Controller {
  static targets = ["audio"]

  seek({ params: { time } }) {
    this.audioTarget.currentTime = time
    this.audioTarget.play()
  }
}
