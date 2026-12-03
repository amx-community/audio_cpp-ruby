# frozen_string_literal: true

require "ffi"

module AudioCpp
  # One task (asr, tts, diar, ...) in one mode on one backend, kept warm across
  # runs. Create it from Model#session.
  #
  # A Session is not meant to be shared between threads: it carries state
  # between calls (a stream in flight, prepared graphs). Its native calls take
  # its Model's lock, so misuse serialises instead of corrupting memory, and
  # sessions of one Model never run concurrently (see Model). Long calls
  # release the GVL, so other Ruby threads keep running meanwhile.
  class Session
    attr_reader :model, :task, :mode, :backend, :threads

    # @api private
    def self.open(model, **settings)
      session = new(model, **settings)
      return session unless block_given?

      begin
        yield session
      ensure
        session.close
      end
    end

    # @api private: use Model#session.
    def initialize(model, task:, mode:, backend:, device:, threads:, impl:, options:)
      @model = model
      @task = AudioCpp.validate_task(task)
      @mode = mode
      @backend = backend
      @threads = threads
      pointer = model.synchronize { create(model, device, impl, options) }
      @handle = Handle.new(pointer, Native.method(:audiocpp_session_free))
    end

    def family
      synchronize { Native.utf8(Native.audiocpp_session_family(pointer)) }
    end

    # Runs one request and returns a Result. The building blocks of the
    # task-specific helpers below:
    #
    # - `audio:` a WAV path, an Audio or an Array of 16 kHz mono samples
    # - `text:` and `language:` the text to speak and its language; for audio
    #   input `language:` alone is the language hint (audiocpp_cli --language)
    # - `voice:` a built-in voice or a cached voice id (--voice-id)
    # - `options:` request options (--request-option); Array values are sent as
    #   list options
    def run(audio: nil, text: nil, language: nil, voice: nil, options: {})
      input = audio && Audio.coerce(audio)
      synchronize do
        Request.open(audio: input, text: text, language: language, voice: voice, options: options) do |request|
          out = FFI::MemoryPointer.new(:pointer)
          status = Native.audiocpp_session_run(pointer, request, out)
          result = out.read_pointer
          begin
            Native.check!(status, "audiocpp_session_run")
            Result.read(result, sample_rate: input&.sample_rate)
          ensure
            Native.audiocpp_result_free(result)
          end
        end
      end
    end

    # Speech to text. `input` is a WAV path, an Audio or an Array of 16 kHz
    # mono samples. `timestamps: true` asks for words with sample positions.
    # Audio goes to the engine at its own rate (models resample it with
    # their own filter); positions are in samples of that rate, and the
    # *_seconds readers account for it.
    def transcribe(input, language: nil, timestamps: false, options: {})
      options = options.merge("return_timestamps" => "true") if timestamps
      run(audio: input, language: language, options: options)
    end

    # Who spoke when. The Result carries #speaker_turns. Diarization models
    # take mono 16 kHz, so other input is converted first (Audio#to_asr_input,
    # linear resampling); positions are then in 16 kHz samples.
    def diarize(input, options: {})
      run(audio: Audio.coerce(input).to_asr_input, options: options)
    end

    # Text to speech; returns the Audio. Raises NotAvailableError if the task
    # produced none.
    def synthesize(text, voice: nil, language: nil, options: {})
      result = run(text: text, voice: voice, language: language, options: options)
      result.audio or raise NotAvailableError, "#{family} returned no audio"
    end

    # Opens a stream (a session created with mode: "streaming"). Request
    # options apply to the whole stream.
    #
    # With a block, yields the Stream and resets the session afterwards
    # unless the block called Stream#finish; returns the block's value.
    #
    #   session.stream do |s|
    #     audio.each_chunk(s.chunk_frames) { |chunk| s.push(chunk) }
    #     s.each_event { |e| print e.text }
    #     s.finish.text
    #   end
    def stream(language: nil, timestamps: false, options: {})
      options = options.merge("return_timestamps" => "true") if timestamps
      stream = Stream.new(self, language: language, options: options)
      return stream unless block_given?

      begin
        yield stream
      ensure
        stream.cancel unless stream.finished?
      end
    end

    # Streams a whole recording through the session in the model's preferred
    # chunks, yielding every Event, and returns the final Result. Without a
    # block returns an Enumerator over the events (whose #each returns the
    # final Result).
    def stream_audio(input, chunk_frames: nil, language: nil, timestamps: false, options: {}, &block)
      unless block
        return enum_for(:stream_audio, input, chunk_frames: chunk_frames, language: language,
          timestamps: timestamps, options: options)
      end

      audio = Audio.coerce(input)
      stream(language: language, timestamps: timestamps, options: options) do |s|
        audio.each_chunk(chunk_frames || s.chunk_frames(audio.sample_rate)) do |chunk|
          s.push(chunk)
          s.each_event(&block)
        end
        s.finish
      end
    end

    # Frees the session. Safe to call twice.
    def close
      synchronize { @handle.close }
    end

    def closed?
      @handle.closed?
    end

    def inspect
      return "#<#{self.class.name} closed>" if closed?

      "#<#{self.class.name} #{family} #{task}/#{mode} #{backend}>"
    end

    # @api private
    def pointer
      @handle.pointer
    end

    # @api private: serialises native calls (the Model's lock).
    def synchronize(&block)
      model.synchronize(&block)
    end

    private

    def create(model, device, impl, options)
      backend_name = FFI::MemoryPointer.from_string(backend)
      config = Native::BackendConfig.new
      config[:backend] = backend_name
      config[:device] = device
      config[:threads] = threads
      out = FFI::MemoryPointer.new(:pointer)
      Options.open(options) do |options_pointer|
        status = if impl
          Native.audiocpp_session_create_with_impl(model.pointer, task, mode, config, impl.to_s, options_pointer, out)
        else
          Native.audiocpp_session_create(model.pointer, task, mode, config, options_pointer, out)
        end
        Native.check!(status, "audiocpp_session_create #{task}/#{mode} on #{backend}")
      end
      out.read_pointer
    end
  end
end
