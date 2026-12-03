# Synchronous text to speech: the phrase is synthesized inside the request and
# returned as an inline WAV. Fine for short phrases; identical phrases come
# from Rails.cache.
class SpeechesController < ApplicationController
  MAX_CHARS = 300
  VOICES = { "voice_1" => "Female (voice_1)", "voice_2" => "Male (voice_2)" }.freeze

  def new
  end

  def show
    text = params[:text].to_s.strip
    voice = VOICES.key?(params[:voice]) ? params[:voice] : VOICES.keys.first
    return render(plain: "Type some text.", status: :unprocessable_content) if text.empty?
    return render(plain: "At most #{MAX_CHARS} characters.", status: :content_too_large) if text.length > MAX_CHARS

    send_data synthesize(text, voice), type: "audio/wav", disposition: "inline", filename: "speech.wav"
  rescue Speech::MissingModel => e
    render plain: e.message, status: :service_unavailable
  end

  private

  def synthesize(text, voice)
    Rails.cache.fetch([ "speech", voice, Digest::SHA256.hexdigest(text) ]) do
      Speech.tts.session(threads: Speech.threads) { |s| s.synthesize(text, voice: voice) }.to_wav_bytes
    end
  end
end
