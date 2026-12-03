# frozen_string_literal: true

require_relative "lib/audio_cpp/version"

Gem::Specification.new do |spec|
  spec.name = "audio_cpp"
  spec.version = AudioCpp::VERSION
  spec.authors = ["ruslan"]
  spec.summary = "Ruby bindings to audio.cpp: speech recognition, diarization and text to speech in-process"
  spec.description = <<~DESC.tr("\n", " ").strip
    FFI bindings to the C API of audio.cpp, a C++/ggml runtime for audio models
    (GigaAM, Whisper, Parakeet, Nemotron diarization, Kokoro and many more), with
    an idiomatic Ruby layer for offline and streaming recognition, diarization
    and synthesis, plus a pure-Ruby WAV reader and writer. The gem builds
    libaudiocpp from a pinned audio.cpp commit at install time.
  DESC
  spec.homepage = "https://github.com/amx-community/audio_cpp-ruby"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.1"

  spec.metadata = {
    "homepage_uri" => spec.homepage,
    "source_code_uri" => spec.homepage,
    "changelog_uri" => "#{spec.homepage}/blob/main/CHANGELOG.md",
    "bug_tracker_uri" => "#{spec.homepage}/issues",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir[
    "lib/**/*.rb",
    "ext/audio_cpp/*.rb",
    "docs/*.md",
    "README.md",
    "CHANGELOG.md",
    "LICENSE"
  ]
  spec.require_paths = ["lib"]
  spec.extensions = ["ext/audio_cpp/extconf.rb"]

  spec.add_dependency "ffi", "~> 1.15"
end
