# frozen_string_literal: true

require "ffi"

module AudioCpp
  # Positions are in samples of the audio the request carried; `sample_rate`
  # is that audio's rate, so the *_seconds readers need nothing else.
  module Timed
    def start_seconds
      start_sample.fdiv(sample_rate)
    end

    def end_seconds
      end_sample.fdiv(sample_rate)
    end

    def duration
      (end_sample - start_sample).fdiv(sample_rate)
    end
  end

  Word = Struct.new(:text, :start_sample, :end_sample, :confidence, :sample_rate, keyword_init: true) do
    include Timed
  end

  Segment = Struct.new(:text, :start_sample, :end_sample, :confidence, :sample_rate, keyword_init: true) do
    include Timed
  end

  # One stretch of one voice. Turns of different speakers may overlap.
  SpeakerTurn = Struct.new(:speaker, :start_sample, :end_sample, :confidence, :text, :sample_rate,
    keyword_init: true) do
    include Timed
  end

  # An opaque payload a family produced (speaker embedding, diarization state, ...).
  # `kind` is a Symbol, `payload` a binary String, `meta` a Hash of Strings.
  Artifact = Struct.new(:kind, :id, :payload, :meta, keyword_init: true)

  # Everything a task returned, copied out of the C result, so it outlives the
  # handle and needs no freeing. Fields a task did not produce are nil or empty.
  class Result
    attr_reader :text, :language, :words, :segments, :speaker_turns, :audio, :named_audio, :artifacts,
      :custom_schema, :custom_data

    def initialize(text: nil, language: nil, words: [], segments: [], speaker_turns: [], audio: nil,
      named_audio: {}, artifacts: [], custom_schema: nil, custom_data: nil)
      @text = text
      @language = language
      @words = words
      @segments = segments
      @speaker_turns = speaker_turns
      @audio = audio
      @named_audio = named_audio
      @artifacts = artifacts
      @custom_schema = custom_schema
      @custom_data = custom_data
    end

    # Distinct speaker ids in order of first appearance.
    def speakers
      speaker_turns.map(&:speaker).uniq
    end

    def to_s
      text.to_s
    end

    def inspect
      parts = []
      parts << "text=#{text.inspect}" if text
      parts << "words=#{words.size}" unless words.empty?
      parts << "segments=#{segments.size}" unless segments.empty?
      parts << "speaker_turns=#{speaker_turns.size}" unless speaker_turns.empty?
      parts << "audio=#{audio.inspect}" if audio
      "#<#{self.class.name} #{parts.join(" ")}>"
    end

    # Copies a borrowed `audiocpp_result *` into Ruby values.
    def self.read(pointer, sample_rate:)
      new(**ResultReader.new(pointer, sample_rate).fields)
    end
  end

  # One streaming event: the same shapes as a Result (the text is the newly
  # decoded part, not the running transcript), plus voice activity.
  class Event < Result
    VoiceActivity = Struct.new(:kind, :sample, :probability, keyword_init: true)

    attr_reader :voice_activity

    def initialize(final: false, voice_activity: [], **fields)
      super(**fields)
      @final = final
      @voice_activity = voice_activity
    end

    def final?
      @final
    end

    # Copies a borrowed `audiocpp_event *` into Ruby values.
    def self.read(pointer, sample_rate:)
      fields = ResultReader.new(Native.audiocpp_event_as_result(pointer), sample_rate).fields
      new(final: Native.audiocpp_event_is_final(pointer) == 1, voice_activity: read_voice_activity(pointer), **fields)
    end

    def self.read_voice_activity(pointer)
      kind = FFI::MemoryPointer.new(:int)
      sample = FFI::MemoryPointer.new(:int64)
      probability = FFI::MemoryPointer.new(:float)
      Array.new(Native.audiocpp_event_voice_activity_count(pointer)) do |index|
        Native.check!(Native.audiocpp_event_voice_activity(pointer, index, kind, sample, probability),
          "audiocpp_event_voice_activity")
        VoiceActivity.new(kind: Native::VoiceActivityKind[kind.read_int], sample: sample.read_int64,
          probability: probability.read_float)
      end
    end
    private_class_method :read_voice_activity

    def inspect
      flags = final? ? " final" : ""
      flags += " voice_activity=#{voice_activity.map(&:kind)}" unless voice_activity.empty?
      super.sub(/>\z/, "#{flags}>")
    end
  end

  # Reads every accessor of a result handle. Internal.
  class ResultReader
    def initialize(pointer, sample_rate)
      @pointer = pointer
      @sample_rate = sample_rate
    end

    def fields
      text, language = text_and_language
      schema, data = custom_schema
      {
        text: text, language: language, words: words, segments: segments, speaker_turns: speaker_turns,
        audio: audio, named_audio: named_audio, artifacts: artifacts, custom_schema: schema, custom_data: data
      }
    end

    private

    attr_reader :pointer, :sample_rate

    def text_and_language
      text = string_out
      language = string_out
      status = Native.audiocpp_result_text(pointer, text, language)
      return [nil, nil] if status == :not_available

      Native.check!(status, "audiocpp_result_text")
      [Native.read_string(text), presence(Native.read_string(language))]
    end

    def custom_schema
      schema = string_out
      data = string_out
      status = Native.audiocpp_result_custom_schema(pointer, schema, data)
      return [nil, nil] if status == :not_available

      Native.check!(status, "audiocpp_result_custom_schema")
      [Native.read_string(schema), Native.read_string(data)]
    end

    def audio
      samples, frames, rate, channels = audio_outs
      status = Native.audiocpp_result_audio(pointer, samples, frames, rate, channels)
      return nil if status == :not_available

      Native.check!(status, "audiocpp_result_audio")
      read_audio(samples, frames, rate, channels)
    end

    def named_audio
      id = string_out
      samples, frames, rate, channels = audio_outs
      Native.audiocpp_result_named_audio_count(pointer).times.to_h do |index|
        Native.check!(Native.audiocpp_result_named_audio(pointer, index, id, samples, frames, rate, channels),
          "audiocpp_result_named_audio")
        [Native.read_string(id), read_audio(samples, frames, rate, channels)]
      end
    end

    def words
      word = string_out
      start, stop, confidence = timing_outs
      Array.new(Native.audiocpp_result_word_count(pointer)) do |index|
        Native.check!(Native.audiocpp_result_word(pointer, index, word, start, stop, confidence),
          "audiocpp_result_word")
        Word.new(text: Native.read_string(word), start_sample: start.read_int64, end_sample: stop.read_int64,
          confidence: confidence.read_float, sample_rate: sample_rate)
      end
    end

    def segments
      text = string_out
      start, stop, confidence = timing_outs
      Array.new(Native.audiocpp_result_segment_count(pointer)) do |index|
        Native.check!(Native.audiocpp_result_segment(pointer, index, start, stop, confidence, text),
          "audiocpp_result_segment")
        Segment.new(text: Native.read_string(text), start_sample: start.read_int64, end_sample: stop.read_int64,
          confidence: confidence.read_float, sample_rate: sample_rate)
      end
    end

    def speaker_turns
      speaker = string_out
      text = string_out
      start, stop, confidence = timing_outs
      Array.new(Native.audiocpp_result_speaker_turn_count(pointer)) do |index|
        Native.check!(Native.audiocpp_result_speaker_turn(pointer, index, start, stop, speaker, confidence, text),
          "audiocpp_result_speaker_turn")
        SpeakerTurn.new(speaker: Native.read_string(speaker), start_sample: start.read_int64,
          end_sample: stop.read_int64, confidence: confidence.read_float, text: presence(Native.read_string(text)),
          sample_rate: sample_rate)
      end
    end

    def artifacts
      kind = FFI::MemoryPointer.new(:int)
      id = string_out
      payload = FFI::MemoryPointer.new(:pointer)
      bytes = FFI::MemoryPointer.new(:size_t)
      Array.new(Native.audiocpp_result_artifact_count(pointer)) do |index|
        Native.check!(Native.audiocpp_result_artifact(pointer, index, kind, id, payload, bytes),
          "audiocpp_result_artifact")
        data = payload.read_pointer
        size = bytes.read(:size_t)
        Artifact.new(kind: Native::ArtifactKind[kind.read_int], id: Native.read_string(id),
          payload: (data.null? || size.zero?) ? "".b : data.read_bytes(size), meta: artifact_meta(index))
      end
    end

    def artifact_meta(index)
      key = string_out
      value = string_out
      Native.audiocpp_result_artifact_meta_count(pointer, index).times.to_h do |meta_index|
        Native.check!(Native.audiocpp_result_artifact_meta(pointer, index, meta_index, key, value),
          "audiocpp_result_artifact_meta")
        [Native.read_string(key), Native.read_string(value)]
      end
    end

    def read_audio(samples, frames, rate, channels)
      count = frames.read(:size_t) * channels.read_int
      data = samples.read_pointer
      values = (data.null? || count.zero?) ? [] : data.read_array_of_float(count)
      Audio.new(values, sample_rate: rate.read_int, channels: channels.read_int)
    end

    def string_out
      FFI::MemoryPointer.new(:pointer)
    end

    def timing_outs
      [FFI::MemoryPointer.new(:int64), FFI::MemoryPointer.new(:int64), FFI::MemoryPointer.new(:float)]
    end

    def audio_outs
      [FFI::MemoryPointer.new(:pointer), FFI::MemoryPointer.new(:size_t), FFI::MemoryPointer.new(:int),
        FFI::MemoryPointer.new(:int)]
    end

    def presence(string)
      (string.nil? || string.empty?) ? nil : string
    end
  end
  private_constant :ResultReader
end
