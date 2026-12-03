# audio_cpp Rails demo

A small Rails 8 app on top of the `audio_cpp` gem from this repository: upload a recording and get its transcript with clickable words and, optionally, who spoke when; type a Russian phrase and hear it.

- **Transcribe**: the upload is stored with Active Storage; an Active Job (Solid Queue, running inside Puma) decodes it with ffmpeg, runs GigaAM-v4 and, with "Speakers" checked, Nemotron 3 Diarization; the page gets the result through Turbo Streams. Clicking a word seeks the player to it.
- **Speak**: GigaEdge TTS synthesizes the phrase inside the request and answers with an inline `audio/wav`; identical phrases come from `Rails.cache`. Text is capped at 300 characters.
- **Models**: what is downloaded, from which pinned revision.

![Transcribe](docs/transcribe.png)

![Speak](docs/speak.png)

![Models](docs/models.png)

## Run

Requirements: Ruby 3.4, SQLite, **ffmpeg** (`apt install ffmpeg` / `brew install ffmpeg`), and what the gem needs to build audio.cpp (CMake, a C++17 compiler, git).

```bash
cd examples/rails_demo
bin/setup      # bundle, build libaudiocpp once, prepare the databases, download the models, start the server
bin/dev        # later: just start it (Puma with Solid Queue) on http://localhost:3000
```

This demo uses the gem from this repository (`gem "audio_cpp", path: "../.."` in its Gemfile). In your own app, take it from rubygems.org instead, and the library is built when Bundler installs the gem:

```ruby
gem "audio_cpp", "~> 0.2"
```

`bin/setup` builds the gem's library in the repository root (the Gemfile uses `gem "audio_cpp", path: "../.."`, and Bundler does not build extensions of path gems) with the three model families the demo uses; set `AUDIOCPP_LIB` to use a library you already have. `--skip-models` skips the download.

Models are fetched by `bin/rails audio_cpp:models:fetch` (about 590 MB) into `storage/models`, or into `AUDIO_CPP_MODELS_DIR` when set. Each file is pinned to a Hugging Face commit and checked against its SHA-256 (`AudioCpp::Models` in the gem); an interrupted download resumes.

| Variable | Meaning |
|---|---|
| `AUDIO_CPP_MODELS_DIR` | where the GGUFs are (default `storage/models`) |
| `AUDIO_CPP_THREADS` | engine threads per inference (default: all processors) |
| `AUDIOCPP_LIB` | use this libaudiocpp instead of the one built into the gem |

## How it is put together

- `app/models/speech.rb`: each model is loaded once per process on first use (in the Solid Queue worker for transcription, in Puma for speech) and kept; jobs and requests open a cheap session on it. Sessions of one model run one at a time.
- `app/jobs/transcribe_job.rb`: ffmpeg to 16 kHz mono WAV, a 10-minute cap, `transcribe(audio, timestamps: true)`, optional `diarize` plus `AudioCpp::Speakers.assign`, then the text, words and turns are stored on the record and broadcast.
- `config/queue.yml`: one worker thread, since one inference already uses every core.
- Development only: there is no production configuration.

## Tests

```bash
AUDIO_CPP_TEST_ASSETS=/path/to/audio.cpp/assets/resources bin/rails test:system
```

System tests run in headless Chrome (the speech response test uses rack_test): upload `sample_16k.wav` and see its transcript, upload `four_speaker_short.wav` with "Speakers" and see several voices, synthesize a phrase and get a WAV. They skip, saying why, when the models or the audio clips are missing. `SCREENSHOTS=1 bin/rails test test/system/screenshots_test.rb` refreshes the pictures above.
