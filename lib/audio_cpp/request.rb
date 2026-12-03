# frozen_string_literal: true

require "ffi"

module AudioCpp
  # Builds an `audiocpp_request`, yields it and frees it. Internal.
  #
  # Option values are strings on the C side; Ruby values are converted with
  # #to_s (true becomes "true"). An Array value is sent as a list option.
  module Request
    module_function

    def open(audio: nil, text: nil, language: nil, voice: nil, options: {})
      pointer = Native.audiocpp_request_create
      raise OutOfMemoryError, "audiocpp_request_create returned NULL" if pointer.null?

      begin
        set_text(pointer, text, language)
        set_audio(pointer, audio) if audio
        set_voice(pointer, voice) if voice
        options.each { |key, value| set_option(pointer, key.to_s, value) }
        yield pointer
      ensure
        Native.audiocpp_request_free(pointer)
      end
    end

    def set_text(pointer, text, language)
      if text
        Native.check!(Native.audiocpp_request_set_text(pointer, text.to_s, language&.to_s), "audiocpp_request_set_text")
      elsif language
        # What audiocpp_cli's --language does for audio input: the option, read by the family.
        Native.check!(Native.audiocpp_request_set_option(pointer, "language", language.to_s), "audiocpp_request_set_option")
      end
    end

    def set_audio(pointer, audio)
      buffer = float_buffer(audio.samples)
      Native.check!(Native.audiocpp_request_set_audio(pointer, buffer, audio.frames, audio.sample_rate, audio.channels), "audiocpp_request_set_audio")
    end

    # audiocpp_cli's --voice-id: a built-in voice or a cached voice state.
    def set_voice(pointer, voice)
      Native.check!(Native.audiocpp_request_set_voice_id(pointer, voice.to_s), "audiocpp_request_set_voice_id")
    end

    def set_option(pointer, key, value)
      return set_list_option(pointer, key, value) if value.is_a?(Array)

      Native.check!(Native.audiocpp_request_set_option(pointer, key, value.to_s), "audiocpp_request_set_option")
    end

    def set_list_option(pointer, key, values)
      strings = values.map { |value| FFI::MemoryPointer.from_string(value.to_s) }
      array = FFI::MemoryPointer.new(:pointer, [strings.size, 1].max)
      array.write_array_of_pointer(strings) unless strings.empty?
      Native.check!(Native.audiocpp_request_set_option_array(pointer, key, array, strings.size), "audiocpp_request_set_option_array")
    end

    # Interleaved float32 samples in native memory (copied by the C side).
    def float_buffer(samples)
      buffer = FFI::MemoryPointer.new(:float, [samples.size, 1].max)
      buffer.write_array_of_float(samples) unless samples.empty?
      buffer
    end
  end
  private_constant :Request
end
