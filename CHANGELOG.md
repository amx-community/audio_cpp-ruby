# Changelog

## 0.2.0 (2026-12-03)

- A build refused because the fetched ref is not the pinned commit now says how to build it anyway (`AUDIOCPP_COMMIT=<sha>`).
- The default engine is upstream audio.cpp `c3ff640d` (main, 2026-12-03; C ABI 0.5), fetched by commit SHA and verified. The amx-community fork stays available for Intel AMX through `AUDIOCPP_GIT_URL`, `AUDIOCPP_GIT_REF` and `AUDIOCPP_COMMIT` (README, "Intel AMX (optional)").
- Expected C ABI 0.5; libraries with ABI 0.4 are still accepted. `audiocpp_stream_set_event_callback` (new in 0.5) is not bound; streaming stays pull-based.
- Behaviour changes against 0.1.0 (built from the fork): word confidence is 0 on upstream (only the fork reports it); GigaAM hotwords, the GigaAM CTC revision and plain openai/whisper checkpoints in `crisperwhisper` are fork additions — build the fork (README, "Intel AMX (optional)") if you need them. On our test files, transcripts, speaker turns and GigaEdge audio are byte-identical to 0.1.0 with the same models; a word start can move by one encoder frame (40 ms).

## 0.1.0 (2026-12-03)

- First version: FFI bindings to every function of audio.cpp's C API (ABI 0.4), with an ABI check at load.
- `AudioCpp::Model`, `Session`, `Stream`: block forms, `#close`, GC finalizers without double frees; native calls serialised per model; long calls release the GVL.
- `Session#transcribe`, `#diarize`, `#synthesize`, `#run`, `#stream`, `#stream_audio`; results as plain Ruby values (`Result`, `Event`, `Word`, `Segment`, `SpeakerTurn`, `Artifact`).
- `AudioCpp::Speakers.assign`: words of a transcript to the speakers of a diarization.
- `AudioCpp::Models`: pinned, SHA-256-checked, resumable downloads of the tested GGUFs.
- `examples/rails_demo`: a Rails 8 demo app (not part of the gem).
- Pure-Ruby WAV reader and writer (16-bit PCM, 32-bit float) and a linear resampler.
- The gem builds libaudiocpp at install time from audio.cpp `amx-2026-12-02-97bf100` (`dd52d2f`), SHA-verified: by default seven popular families (`AUDIOCPP_MODELS=full` for all, or a list); `AUDIOCPP_LIB` skips the build.
- Loading a model of a family that is not built in says so and names the `AUDIOCPP_MODELS` to reinstall with; `AudioCpp.build_info`.
- `AudioCpp::Models.fetch` takes `revision:`, `sha256:` and `size:` overrides.
- The library is installed as CMake lays it out (versioned file plus symlinks), so its SONAME / install name points at a real file.
