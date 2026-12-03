# audio_cpp

[![Gem Version](https://img.shields.io/gem/v/audio_cpp)](https://rubygems.org/gems/audio_cpp)

Ruby bindings to [audio.cpp](https://github.com/0xShug0/audio.cpp), a C++/ggml runtime for audio models: speech recognition (offline and streaming), speaker diarization, text to speech and more, in-process, on the CPU or a GPU.

The gem talks to audio.cpp's stable C API (`include/audiocpp.h`) through [FFI](https://github.com/ffi/ffi) and adds a small Ruby layer on top: models and sessions with deterministic cleanup, results as plain Ruby values, pull-based streaming, and a pure-Ruby WAV reader and writer.

Bindings to audio.cpp; not affiliated with its authors.

## Install

```bash
gem install audio_cpp
```

or in a Gemfile:

```ruby
gem "audio_cpp", "~> 0.2"
```

The gem ships no prebuilt binary (see [docs/precompiled-gems.md](docs/precompiled-gems.md)): installing it fetches audio.cpp at a pinned commit, verifies the commit SHA, and builds `libaudiocpp` with CMake into the gem's directory. You need `cmake` (3.21+), `git` and a C++17 compiler (Debian/Ubuntu: `apt install cmake g++ git`; macOS: `xcode-select --install && brew install cmake`). `ninja` is used when present.

By default the gem builds a short list of popular families (about 1.5 minutes with 8 jobs on a recent x86 server; longer on a laptop):

| Family | What |
|---|---|
| `gigaam_asr` | GigaAM v3/v4/Multilingual speech recognition, offline and streaming |
| `crisperwhisper` | CrisperWhisper 2.0, a Whisper model for verbatim transcription, offline and streaming (plain `openai/whisper-*` checkpoints run on this family only in the AMX fork, see below) |
| `parakeet_tdt` | NVIDIA Parakeet-TDT, offline and streaming |
| `nemotron_3_diar` | Nemotron 3 Diarization (who spoke when) |
| `kokoro_tts` | Kokoro 82M text to speech (most languages need eSpeak-ng data, see audio.cpp's `docs/espeak_phonemizer.md`) |
| `gigaedge_tts` | GigaEdge TTS (Russian) |
| `cosyvoice3` | CosyVoice3 text to speech and voice cloning |

Silero VAD and MarbleNet VAD are always built in. Every family takes longer (about 5 minutes with 8 jobs on the same machine); a list builds exactly what it names:

```bash
AUDIOCPP_MODELS=full gem install audio_cpp
AUDIOCPP_MODELS=gigaam_asr,nemotron_3_diar gem install audio_cpp
```

`AudioCpp.families` lists what the installed library has, and `AudioCpp.build_info` how it was built. Loading a model of a family that is not built in raises an error that says so and which `AUDIOCPP_MODELS` to reinstall with.

To use a `libaudiocpp` you built yourself (with `-DAUDIOCPP_BUILD_C_API=ON`), skip the build:

```bash
AUDIOCPP_LIB=/path/to/libaudiocpp.so gem install audio_cpp
export AUDIOCPP_LIB=/path/to/libaudiocpp.so   # at run time too
```

At run time the library is looked up in this order: `ENV["AUDIOCPP_LIB"]`, the copy built into the gem, then the system loader's paths. The gem refuses a library with another C ABI major (or an older minor) than it was written for, with an `AudioCpp::AbiMismatchError`.

| Build variable | Meaning |
|---|---|
| `AUDIOCPP_MODELS` | unset: the default list above; `full`: every family; `core`: only the built-in VADs; or a comma-separated list of model targets |
| `AUDIOCPP_LIB` | use this library, skip the build |
| `AUDIOCPP_JOBS` | parallel build jobs (default: processor count) |
| `AUDIOCPP_NATIVE` | `0` for portable CPU kernels instead of `-march=native` |
| `AUDIOCPP_CMAKE_ARGS` | extra CMake arguments, e.g. `-DENGINE_ENABLE_VULKAN=ON` or `-DENGINE_ENABLE_CUDA=ON` |
| `AUDIOCPP_SOURCE_DIR` | build this audio.cpp checkout instead of fetching one |
| `AUDIOCPP_GIT_URL`, `AUDIOCPP_GIT_REF`, `AUDIOCPP_COMMIT` | fetch another remote, ref or commit (the fetched commit must equal `AUDIOCPP_COMMIT`) |
| `AUDIOCPP_BUILD_DIR` | keep the sources and build tree there for incremental rebuilds |

Only WAV is read by the gem (16-bit PCM or 32-bit float, any rate and channel count). Convert anything else outside the gem, e.g. `ffmpeg -i in.mp3 -ac 1 -ar 16000 -c:a pcm_s16le in.wav`.

## Quick start

### Round trip in one file

https://github.com/user-attachments/assets/1f143105-a944-4cbc-a741-8dafef4c2d1b

[`examples/round_trip.rb`](examples/round_trip.rb) downloads two models, synthesizes a Russian phrase with GigaEdge TTS,
saves it and recognizes it again with GigaAM-v4 (about 50 lines, every step timed):

```bash
gem install audio_cpp
ruby examples/round_trip.rb     # models go to ./models; MODELS=dir to reuse a folder
```

A first run on a MacBook Air M1 (the downloads take most of it; a second run starts in under a second):

```
[13:42:43] 1. Models in /Users/you/models
   gigaedge-tts: 207 of 207 MB
[13:43:04]    gigaedge-tts-f16.gguf, 207 MB
   gigaam-v4: 270 of 270 MB
[13:43:31]    gigaam-v4-rnnt-q8_0.gguf, 270 MB
[13:43:31]    done in 47.8 s
[13:43:31] 2. Synthesizing «Привет! Это проверка синтеза и распознавания речи.»
[13:43:34]    done in 3.4 s
[13:43:34] 3. Saved /Users/you/demo.wav (4.0 s of speech)
[13:43:34] 4. Recognizing it
[13:43:34]    done in 0.5 s
[13:43:34]    «Привет! Это проверка синтеза и распознавания речи.»
```

The synthesized phrase from that run: [`examples/round_trip-demo.wav`](examples/round_trip-demo.wav) (4 s, 24 kHz).

### Speech recognition

```ruby
require "audio_cpp"

AudioCpp::Model.load("gigaam-v4-rnnt-q8_0.gguf") do |model|
  model.family            # => "gigaam_asr"
  model.languages         # => ["ru", "en"]
  model.session(threads: 8) do |session|
    result = session.transcribe("speech.wav", timestamps: true)
    puts result.text
    result.words.each { |w| puts format("%6.2f %s", w.start_seconds, w.text) }
  end
end
```

`transcribe` takes a WAV path, an `AudioCpp::Audio`, or an Array of 16 kHz mono Float samples. Session options are the model's `--session-option`s, request options its `--request-option`s:

```ruby
model.session(options: {"gigaam_asr.head" => "raw"})          # lowercase, no punctuation
session.transcribe(audio, language: "es")                     # Multilingual-v2's language hint
model.options(:session).map(&:name)                           # what the model accepts
```

### Streaming

```ruby
AudioCpp::Model.load("gigaam-v4-rnnt-q8_0.gguf") do |model|
  model.session(mode: :streaming, options: {"gigaam_asr.future_context_ms" => 160}) do |session|
    session.stream do |stream|
      microphone.each_chunk(stream.chunk_frames) do |chunk|   # 16 kHz mono Float Arrays or Audio
        stream.push(chunk)
        stream.each_event { |event| print event.text }
      end
      puts stream.finish.text   # the complete transcript, including the tail
    end
  end
end
```

Events carry what is new since the previous event. Text a model decodes only when the stream ends is in the `Result` of `finish`, not in an event, so take the final transcript from there. The gem pulls events (`audiocpp_stream_push` and `audiocpp_stream_next_event`); it does not bind the push-style `audiocpp_stream_set_event_callback` that C ABI 0.5 added. For a whole file there is a shortcut that pushes the model's preferred chunks:

```ruby
result = session.stream_audio("speech.wav") { |event| print event.text }
events = session.stream_audio("speech.wav")   # an Enumerator; events.each { ... } returns the Result
```

### Diarization

```ruby
audio = AudioCpp::Audio.read("meeting.wav").to_asr_input        # mono 16 kHz
turns = AudioCpp::Model.load("nemotron-3-diarization-q8_0.gguf") do |model|
  model.session(task: :diar) { |s| s.diarize(audio).speaker_turns }
end
turns.each { |t| puts format("%s %6.2f–%6.2f", t.speaker, t.start_seconds, t.end_seconds) }

words = asr_session.transcribe(audio, timestamps: true).words
AudioCpp::Speakers.assign(words, turns).each { |u| puts "#{u.speaker}: #{u.text}" }
```

### Text to speech

```ruby
AudioCpp::Model.load("gigaedge-tts-f16.gguf") do |model|
  model.session do |session|
    audio = session.synthesize("Привет! Это синтез речи.", voice: "voice_2")
    audio.sample_rate   # => 24000
    audio.to_wav("hello.wav")
  end
end
```

`synthesize` returns an `AudioCpp::Audio` (interleaved Float32 samples, sample rate, channels); `to_wav(path)` writes it, `to_wav_bytes` returns the file as a String. `voice:` is the CLI's `--voice-id`; family-specific settings go in `options:` (e.g. `{"speed" => 1.2, "seed" => 1}`).

### Anything else

`Session#run(audio:, text:, language:, voice:, options:)` runs any task and returns a `Result` with every output the task produced: `text`, `language`, `words`, `segments`, `speaker_turns`, `audio`, `named_audio`, `artifacts`, `custom_schema`/`custom_data`. `AudioCpp::Native` exposes every C function as-is if you need something the Ruby layer does not cover.

## Using it in a web app

### Recommended: Active Storage and a background job

Inference takes seconds to minutes, so keep it out of the request: save the upload, enqueue a job, show the result when it is there. Load the model once per worker process (after the fork, so lazily) and open a session per job.

```ruby
# app/models/speech.rb
module Speech
  LOCK = Mutex.new

  # One model per process, loaded on first use.
  def self.asr
    LOCK.synchronize { @asr ||= AudioCpp::Model.load(ENV.fetch("ASR_GGUF")) }
  end

  # Decodes any upload to 16 kHz mono WAV with ffmpeg.
  def self.to_wav(input, dir)
    File.join(dir, "input.wav").tap do |wav|
      system("ffmpeg", "-nostdin", "-loglevel", "error", "-i", input, "-ac", "1", "-ar", "16000",
        "-c:a", "pcm_s16le", wav, exception: true)
    end
  end
end

# app/controllers/recordings_controller.rb
def create
  recording = Recording.create!(audio: params.require(:audio), status: "queued")   # has_one_attached :audio
  TranscribeJob.perform_later(recording)
  redirect_to recording
end

# app/jobs/transcribe_job.rb
class TranscribeJob < ApplicationJob
  queue_as :speech

  def perform(recording)
    recording.audio.open do |file|
      Dir.mktmpdir do |dir|
        result = Speech.asr.session(threads: 4) do |session|
          session.transcribe(Speech.to_wav(file.path, dir), timestamps: true)
        end
        recording.update!(status: "done", transcript: result.text,
          words: result.words.map { |w| {text: w.text, start: w.start_seconds, end: w.end_seconds} })
      end
    end
  end
end
```

For long files, show progress with Turbo Streams by pushing the audio through a streaming session (a model that supports `asr/streaming`, such as GigaAM-v4) and broadcasting the text as it grows:

```ruby
text = +""
last = Time.at(0)
result = Speech.asr.session(mode: :streaming, threads: 4) do |session|
  session.stream_audio(wav) do |event|
    text << event.text.to_s
    next if Time.now - last < 2

    last = Time.now
    Turbo::StreamsChannel.broadcast_update_to(recording, target: "transcript", html: ERB::Util.h(text))
  end
end
recording.update!(status: "done", transcript: result.text)
```

Give the speech queue as many job threads as you have models loaded (see "Threads" below): with one model per process, run that queue with concurrency 1 and `threads:` close to the number of cores.

### Small sites and demos: synchronous

For short clips you can answer in the request. Cap the input length, and bound concurrent inference with a small pool, one model per slot:

```ruby
# config/initializers/speech.rb
SPEECH_POOL = Thread::Queue.new.tap do |pool|
  2.times { pool << AudioCpp::Model.load(ENV.fetch("ASR_GGUF")).session(threads: Etc.nprocessors / 2) }
end

def with_speech_session
  session = SPEECH_POOL.pop
  yield session
ensure
  SPEECH_POOL << session if session
end

# app/controllers/transcriptions_controller.rb
def create
  Dir.mktmpdir do |dir|
    audio = AudioCpp::Audio.read(Speech.to_wav(params.require(:audio).path, dir))
    return head(413) if audio.duration > 60   # hard cap on input length

    render json: {text: with_speech_session { |s| s.transcribe(audio).text }}
  end
end

# app/controllers/speech_controller.rb (a TTS session from its own pool)
def show
  text = params.require(:text).to_s[0, 500]
  audio = with_tts_session { |s| s.synthesize(text, voice: "voice_1") }
  send_data audio.to_wav_bytes, type: "audio/wav", disposition: "inline"
end
```

Size the pool so that pool size × `threads:` is about the number of cores; a single `Mutex` around one session is the simplest version. With Puma in cluster mode every worker loads its own models, so count memory per worker.

### A complete example

[examples/rails_demo](examples/rails_demo) is a small Rails 8 app (Active Storage, Solid Queue in Puma, Turbo Streams) with transcription, diarization and speech pages, built on these patterns.

## Threads, the GVL and cleanup

- What the C API promises (`docs/c_api.md`): handles are not individually thread-safe; separate handles may be used concurrently from separate threads. It does not promise that two sessions of one loaded model can run at the same time (audio.cpp's own server runs one request per loaded model unless a family declares more).
- So the gem serialises all native calls on one `Model` and its sessions with the model's lock. Sharing a `Model` across threads is safe but serial. For parallel inference load one `Model` per worker. Do not share a `Session` between threads: it holds per-call state (a stream in flight); misuse is serialised by the lock, but streams from two threads would interleave.
- Long calls (model load, session creation, runs, stream push/next/finish/reset) release the GVL, so other Ruby threads (Puma's, Sidekiq's) keep running while one thread is inside audio.cpp.
- `audiocpp_last_error` is thread-local; the gem reads it right after the failing call on the same thread. With Ruby's M:N thread scheduler (`RUBY_MN_THREADS=1`) a Ruby thread may change native threads between calls; errors may then lose their detail text.
- Every handle is freed exactly once: by the block form, by `#close`, or by a GC finalizer as a safety net. Freeing out of order is safe (a session keeps its model alive internally).
- `AudioCpp.on_log(level: :warn) { |level, message| ... }` routes the engine's log lines, `AudioCpp.silence_logs` drops them, `AudioCpp.on_log` without a block restores stderr. The block may run on an engine thread: keep it short.

## Errors

Failed C calls raise a subclass of `AudioCpp::Error` with `#status` (a Symbol), `#status_name`, `#detail` (`audiocpp_last_error`) and `#operation`: `InvalidArgumentError`, `UnsupportedFamilyError`, `ModelLoadError`, `EngineError`, `OutOfMemoryError`, `OutOfRangeError`, `NotAvailableError`. Loading problems raise `LibraryError` / `AbiMismatchError`, use after `#close` raises `ClosedError`, an unreadable WAV `UnsupportedFormatError`.

## Models

audio.cpp loads GGUF files (and some families' original safetensors packages). Pass the file path; the family is identified from it, or give `family:`.

| Model | Family | Where |
|---|---|---|
| GigaAM-v4 RNN-T (Russian, English; offline and streaming) | `gigaam_asr` | [amx-community/GigaAM-v4-GGUF](https://huggingface.co/amx-community/GigaAM-v4-GGUF) |
| GigaAM v3, Multilingual, Multilingual-v2 | `gigaam_asr` | [audio-cpp/audio.cpp-gguf](https://huggingface.co/audio-cpp/audio.cpp-gguf/tree/main/GigaAM-ASR-GGUF) |
| GigaEdge TTS (Russian, two voices) | `gigaedge_tts` | [amx-community/GigaEdge-TTS-GGUF](https://huggingface.co/amx-community/GigaEdge-TTS-GGUF) |
| Nemotron 3 Diarization (up to 8 speakers) | `nemotron_3_diar` | [audio-cpp/Nemotron-3-Diarization-GGUF](https://huggingface.co/audio-cpp/Nemotron-3-Diarization-GGUF) |
| Most other families (Whisper, Parakeet, Kokoro, ...) | see below | [audio-cpp/audio.cpp-gguf](https://huggingface.co/audio-cpp/audio.cpp-gguf) and the other `audio-cpp/*` repositories named in audio.cpp's `model_specs/` |

Each model has its own license, separate from this gem's and audio.cpp's; check the model card before use.

The files these bindings are tested with can be downloaded by the gem, pinned to a Hugging Face commit and checked against their SHA-256 (an interrupted download resumes):

```ruby
AudioCpp::Models.catalog.map(&:id)   # => ["gigaam-v4", "gigaam-multilingual-v2", "nemotron-3-diarization", "gigaedge-tts"]
path = AudioCpp::Models.fetch("gigaam-v4", dir: "models", progress: ->(done, total) { print "." })
AudioCpp::Models.fetch("gigaam-v4", dir: "models", revision: "<commit>", sha256: "<sha256>")   # another revision
AudioCpp::Models.fetch(AudioCpp::Models::Spec.new(id: "mine", repo: "org/repo", revision: "<commit>",
  file: "model.gguf", sha256: "<sha256>"), dir: "models")                                     # any file
```

Silero VAD ships with audio.cpp; the gem build installs it next to the library, and `AudioCpp.silero_vad_path` returns its path (for example for `"gigaam_asr.vad_model_path"`).

## Supported families

`AudioCpp.families` lists what the loaded library was built with (the default build has the seven families above, the names Parakeet-TDT also answers to — `fluid_speech`, `haas_asr`, `phonon2_asr`, `underdog_bark3` — and the two VADs). A full build of the pinned commit (`AUDIOCPP_MODELS=full`) has 165:

`ace_step`, `apollo`, `ast_audioset`, `audio8_asr`, `audio8_tts`, `audio_flamingo`, `audiosr`, `auk`, `breeze_tts`, `bs_roformer`, `builtin_audio_utils`, `canary_asr`, `ced`, `chatterbox`, `chatterbox_turbo`, `citrinet_asr`, `cohere_asr`, `confucius4_r2t2`, `confucius4_tts`, `controlfoley`, `cosyvoice3`, `crisperwhisper`, `dettato`, `ditto`, `dots_tts`, `dramabox`, `earshot2_vad`, `earshot_vad`, `echo_tts`, `edda_asr`, `f5_tts`, `firered_audio`, `firered_vad`, `fireredtts3`, `fish_audio`, `fish_drama3`, `fluid_speech`, `foundation_1`, `fun_asr_nano`, `gigaam_asr`, `gigaedge_tts`, `glm_tts`, `gradium_phonon`, `granite5asr`, `granite_speech5`, `haas_asr`, `heartmula`, `higgs_audio_stt`, `higgs_audio_tts`, `htdemucs`, `htdemucs_6stems`, `hviske_asr`, `hviske_asr_v6`, `index_echo`, `index_tts2`, `inflect_v2`, `irodori_tts`, `kale_tts`, `kitten_tts`, `kitten_tts2`, `kokoro_tts`, `kroko_asr`, `kugelaudio`, `latentsync`, `lfm2_audio`, `lfm3_audio`, `lfm_d1_omni`, `liveavatar`, `m5_tts`, `magenta_realtime_2`, `magpie_tts`, `marblenet_vad`, `maya1`, `meanvc2`, `mel_band_roformer`, `micro_wake_word`, `midashenglm_gen`, `ming3_audio`, `ming3_tts`, `minimax_h3`, `minimax_music3`, `miocodec`, `miotts`, `mira_tts`, `mms_forced_aligner`, `moonshine_asr`, `moss_soundeffect`, `moss_transcribe_diarize`, `moss_tts_local`, `moss_tts_nano`, `moss_tts_v15`, `moss_ttsd`, `moss_voicegen`, `mossformer2`, `mulacover`, `muscriptor`, `nemo_conformer_ctc`, `nemotron_3_diar`, `nemotron_asr`, `nemotron_transcribe`, `neutts`, `niagara_asr`, `omnivoice`, `open_wake_word`, `outetts`, `owsm`, `owsm_ctc`, `parakeet_tdt`, `personaplex`, `phonon2_asr`, `piper_tts`, `plapre`, `pocket_tts`, `pocket_tts_small`, `pulsevad`, `qwen3_asr`, `qwen3_forced_aligner`, `qwen3_tts`, `realtime_reuse`, `reuse`, `reverb`, `rosvot`, `rvc`, `sam_audio`, `samsone`, `sanotts`, `seed_vc`, `sense_asr`, `sheetsage2`, `sherpa_kws`, `sidon`, `silero_vad`, `smart_turn`, `soprano_tts`, `sopro_tts`, `sortformer_diar`, `sortformer_diar_v2`, `soulx_flashhead`, `soulx_singer`, `stable_audio`, `supertonic`, `talkinghead`, `tf_gridnet`, `tiny_voca`, `tone_color_vc`, `underdog_bark3`, `universr`, `vevo2`, `vibeasr`, `vibevoice`, `vibevoice_asr`, `vibevoice_asr_streaming`, `vieneu_v3_turbo`, `voice_isolator`, `voxcpm1`, `voxcpm2`, `voxmel_tts`, `voxtral_realtime`, `voxtral_tts`, `whistle_asr`, `xtts_v2`, `yue2`, `zipvoice`, `zonos2`, `zonos3`.

## Platforms

- Linux x86_64, CPU. The gem builds upstream [0xShug0/audio.cpp](https://github.com/0xShug0/audio.cpp) at a pinned `main` commit; see "Intel AMX (optional)" below for the fork.
- macOS arm64, CPU or Metal. The library is built with Metal (shaders embedded), but sessions run on the CPU unless you ask: `model.session(backend: "metal")`. The default backend is `"cpu"` on every platform.
- Other backends (CUDA, Vulkan, ...) through `AUDIOCPP_CMAKE_ARGS`; untested by this gem.
- Windows is not supported yet.

Ruby 3.1 or newer.

### Intel AMX (optional)

The [amx-community fork](https://github.com/amx-community/audio.cpp) adds Intel AMX paths (Sapphire Rapids and newer Xeons; on other CPUs they stay off) and a few GigaAM and Whisper extras that are not upstream yet: GigaAM-v4 word confidence, hotwords and the `ctc` revision, plain `openai/whisper-*` checkpoints on the `crisperwhisper` family. Its texts are not always bit for bit those of upstream, because the AMX paths round to BF16 or INT8. To build the gem against it:

```bash
AUDIOCPP_GIT_URL=https://github.com/amx-community/audio.cpp.git AUDIOCPP_GIT_REF=amx-2026-12-02-97bf100 \
AUDIOCPP_COMMIT=dd52d2f1431c9434ffe9b7d3edbba4e47034f9c8 gem install audio_cpp
```

The fork at that tag has C ABI 0.4, which this version of the gem still accepts.

## Development

```bash
bundle install
bundle exec rake compile        # builds lib/audio_cpp/native/libaudiocpp.* (same variables as gem install)
bundle exec rake test           # unit tests, no models needed
AUDIO_CPP_TEST_GIGAAM=gigaam-v4-rnnt-q8_0.gguf AUDIO_CPP_TEST_TTS=gigaedge-tts-f16.gguf \
AUDIO_CPP_TEST_DIAR=nemotron-3-diarization-q8_0.gguf AUDIO_CPP_TEST_ASSETS=audio.cpp/assets/resources \
AUDIO_CPP_TEST_CLI=audio.cpp/build/bin/audiocpp_cli bundle exec rake test:integration
bundle exec rake standard
```

The integration tests skip what their variables do not point at. `AUDIO_CPP_TEST_CLI` is an `audiocpp_cli` built from the same audio.cpp commit; the offline transcript must be byte-identical to it. See [docs/precompiled-gems.md](docs/precompiled-gems.md) for the plan for binary gems.

## License

The gem's code is MIT (see [LICENSE](LICENSE)). audio.cpp, which the gem builds and loads, is Apache-2.0. Models have their own licenses.
