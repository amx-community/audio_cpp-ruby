# frozen_string_literal: true

require "ffi"

module AudioCpp
  # A pull-based stream on a streaming Session: push audio, read the events it
  # produced, finish for the complete Result. Get one from Session#stream.
  #
  # Events carry what is new since the previous one (for ASR, the newly
  # decoded text). Text a model decodes only at the end of the stream comes in
  # the Result of #finish, not as an event, so take the final transcript from
  # there.
  class Stream
    def initialize(session, language: nil, options: {})
      @session = session
      @pending = []
      @position = 0
      @sample_rate = nil
      @finished = false
      session.synchronize do
        Request.open(language: language, options: options) do |request|
          Native.check!(Native.audiocpp_stream_start(session.pointer, request), "audiocpp_stream_start")
        end
      end
    end

    # :audio_chunks for streams fed with audio, :none for text-driven ones.
    def input_kind
      policy[:input]
    end

    # The chunk size the model prefers, in frames at `sample_rate`. Push this
    # much per call where you can.
    def chunk_frames(sample_rate = Audio::ASR_SAMPLE_RATE)
      seconds = policy[:seconds]
      return (seconds * sample_rate).round if seconds.positive?

      policy[:samples].positive? ? policy[:samples] : (sample_rate * 0.16).round
    end

    # Feeds one chunk: an Audio, or an Array of mono samples at `sample_rate`.
    # The events it produced are queued for #each_event. Returns self.
    def push(chunk, sample_rate: Audio::ASR_SAMPLE_RATE)
      raise Error, "stream already finished" if finished?

      audio = chunk.is_a?(Audio) ? chunk : Audio.new(chunk, sample_rate: sample_rate)
      @sample_rate ||= audio.sample_rate
      buffer = Request.float_buffer(audio.samples)
      out = FFI::MemoryPointer.new(:pointer)
      @session.synchronize do
        status = Native.audiocpp_stream_push(@session.pointer, buffer, audio.frames, audio.sample_rate,
          audio.channels, @position, out)
        Native.check!(status, "audiocpp_stream_push")
      end
      # Interleaved sample count, as audiocpp_cli counts start_sample.
      @position += audio.samples.size
      take_event(out.read_pointer)
      self
    end

    # Yields every event produced so far (queued by #push, then the ones the
    # model queued itself) and forgets them. Returns an Enumerator without a
    # block.
    def each_event
      return enum_for(:each_event) unless block_given?

      drain_queue
      yield @pending.shift until @pending.empty?
      self
    end

    # The events produced so far, as an Array.
    def events
      each_event.to_a
    end

    # Ends the stream and returns the complete Result. The session is ready for
    # a new stream afterwards.
    def finish
      raise Error, "stream already finished" if finished?

      @session.synchronize do
        out = FFI::MemoryPointer.new(:pointer)
        status = Native.audiocpp_stream_finish(@session.pointer, out)
        result = out.read_pointer
        begin
          Native.check!(status, "audiocpp_stream_finish")
          Result.read(result, sample_rate: @sample_rate)
        ensure
          Native.audiocpp_result_free(result)
          @finished = true
          Native.audiocpp_stream_reset(@session.pointer)
        end
      end
    end

    # Drops the stream without decoding its tail.
    def cancel
      return if finished?

      @finished = true
      @session.synchronize { Native.audiocpp_stream_reset(@session.pointer) } unless @session.closed?
      nil
    end

    def finished?
      @finished
    end

    private

    def policy
      @policy ||= @session.synchronize do
        input = FFI::MemoryPointer.new(:int)
        samples = FFI::MemoryPointer.new(:int64)
        seconds = FFI::MemoryPointer.new(:double)
        Native.check!(Native.audiocpp_stream_policy(@session.pointer, input, nil, samples, seconds),
          "audiocpp_stream_policy")
        {input: Native::StreamInputKind[input.read_int], samples: samples.read_int64, seconds: seconds.read_double}
      end
    end

    def drain_queue
      out = FFI::MemoryPointer.new(:pointer)
      loop do
        @session.synchronize do
          Native.check!(Native.audiocpp_stream_next_event(@session.pointer, out), "audiocpp_stream_next_event")
        end
        event = out.read_pointer
        break if event.null?

        take_event(event)
      end
    end

    def take_event(pointer)
      return if pointer.null?

      begin
        event = Event.read(pointer, sample_rate: @sample_rate)
      ensure
        Native.audiocpp_event_free(pointer)
      end
      @pending << event unless empty_event?(event)
    end

    # A push that produced nothing still returns an event; keep only real ones.
    def empty_event?(event)
      (event.text.nil? || event.text.empty?) && !event.final? && event.voice_activity.empty? && event.words.empty? &&
        event.segments.empty? && event.speaker_turns.empty? && event.audio.nil? && event.named_audio.empty? &&
        event.artifacts.empty?
    end
  end
end
