# Text to speech and back: synthesizes a Russian phrase with GigaEdge TTS,
# saves it as demo.wav and recognizes it with GigaAM-v4.
#
#   gem install audio_cpp
#   ruby round_trip.rb            # models go to ./models (MODELS=dir to change)

require "audio_cpp"

PHRASE = "Привет! Это проверка синтеза и распознавания речи."
MODELS = ENV.fetch("MODELS", "models")
AudioCpp.silence_logs # the engine's own log lines (ggml_metal_…) stay out of the output

def log(text)
  puts "[#{Time.now.strftime("%H:%M:%S")}] #{text}"
end

def step(title)
  log title
  started = Time.now
  result = yield
  log "   done in #{(Time.now - started).round(1)} s"
  result
end

def download(id)
  shown = false
  path = AudioCpp::Models.fetch(id, dir: MODELS, progress: proc { |done, total|
    shown = true
    print "\r   #{id}: #{done / 1_000_000} of #{total / 1_000_000} MB"
  })
  puts if shown
  log "   #{File.basename(path)}, #{File.size(path) / 1_000_000} MB"
  path
end

tts, asr = step("1. Models in #{File.expand_path(MODELS)}") do
  [download("gigaedge-tts"), download("gigaam-v4")]
end

audio = step("2. Synthesizing «#{PHRASE}»") do
  AudioCpp::Model.load(tts) do |model|
    model.session do |session|
      session.synthesize(PHRASE)
    end
  end
end

wav = File.join(Dir.pwd, "demo.wav")
audio.to_wav(wav)
log "3. Saved #{wav} (#{audio.duration.round(1)} s of speech)"

text = step("4. Recognizing it") do
  AudioCpp::Model.load(asr) do |model|
    model.session do |session|
      session.transcribe(audio).text
    end
  end
end
log "   «#{text}»"
