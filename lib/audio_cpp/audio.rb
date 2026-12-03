# frozen_string_literal: true

module AudioCpp
  # Interleaved float PCM in [-1.0, 1.0] with its sample rate and channel count.
  # Immutable: every transformation returns a new Audio.
  class Audio
    ASR_SAMPLE_RATE = 16_000

    attr_reader :samples, :sample_rate, :channels

    # Reads a WAV file (16-bit PCM or 32-bit float). For other formats convert
    # first, e.g. `ffmpeg -i in.mp3 -ac 1 -ar 16000 out.wav`.
    def self.read(path)
      WAV.read(path)
    end

    # Turns what a caller passed as "audio" into an Audio: a WAV path, an Audio,
    # or an Array of Float samples (taken as mono at `sample_rate`).
    def self.coerce(input, sample_rate: ASR_SAMPLE_RATE)
      if input.is_a?(Audio) then input
      elsif input.is_a?(Array) then new(input, sample_rate: sample_rate)
      elsif input.is_a?(String) || input.respond_to?(:to_path) then read(input.to_s)
      else raise ArgumentError, "expected a WAV path, an AudioCpp::Audio or an Array of samples, got #{input.class}"
      end
    end

    def initialize(samples, sample_rate:, channels: 1)
      raise ArgumentError, "samples must be an Array" unless samples.is_a?(Array)
      raise ArgumentError, "sample_rate must be a positive Integer" unless sample_rate.is_a?(Integer) && sample_rate.positive?
      raise ArgumentError, "channels must be a positive Integer" unless channels.is_a?(Integer) && channels.positive?
      raise ArgumentError, "#{samples.size} samples do not split into #{channels} channels" unless (samples.size % channels).zero?

      @samples = samples.frozen? ? samples : samples.dup.freeze
      @sample_rate = sample_rate
      @channels = channels
      freeze
    end

    # Samples per channel.
    def frames
      samples.size / channels
    end

    # Length in seconds.
    def duration
      frames.fdiv(sample_rate)
    end

    def empty?
      samples.empty?
    end

    # Averages the channels into one.
    def mono
      return self if channels == 1

      mixed = samples.each_slice(channels).map { |frame| frame.sum / channels }
      Audio.new(mixed, sample_rate: sample_rate)
    end

    # Linear interpolation to another rate; see Resampler for its limits.
    def resample(rate)
      return self if rate == sample_rate

      resampled = Resampler.linear(samples, from: sample_rate, to: rate, channels: channels)
      Audio.new(resampled, sample_rate: rate, channels: channels)
    end

    # Mono 16 kHz, the input most speech models expect.
    def to_asr_input
      mono.resample(ASR_SAMPLE_RATE)
    end

    # Yields consecutive pieces of `frames` frames each as Audio (the last one
    # may be shorter). Returns an Enumerator without a block.
    def each_chunk(frames)
      raise ArgumentError, "chunk size must be positive" unless frames.positive?
      return enum_for(:each_chunk, frames) unless block_given?

      samples.each_slice(frames * channels) do |slice|
        yield Audio.new(slice, sample_rate: sample_rate, channels: channels)
      end
      self
    end

    # Writes a WAV file: `format: :pcm16` (default) or `:float32`.
    def to_wav(path, format: :pcm16)
      WAV.write(path, self, format: format)
    end

    # The WAV file as a binary String, e.g. for `send_data`.
    def to_wav_bytes(format: :pcm16)
      WAV.encode(self, format: format)
    end

    def ==(other)
      other.is_a?(Audio) && sample_rate == other.sample_rate && channels == other.channels && samples == other.samples
    end
    alias_method :eql?, :==

    def hash
      [samples, sample_rate, channels].hash
    end

    def inspect
      format("#<%s %.2fs %d Hz %d ch>", self.class.name, duration, sample_rate, channels)
    end
  end
end
