# frozen_string_literal: true

module AudioCpp
  # Sample-rate conversion by linear interpolation.
  #
  # Good enough to bring speech to the 16 kHz most ASR models want. It has no
  # anti-aliasing filter, so downsampling music or anything with energy above
  # the new Nyquist frequency aliases; use ffmpeg or sox for that.
  module Resampler
    module_function

    # `samples` is interleaved; returns a new interleaved Array.
    def linear(samples, from:, to:, channels: 1)
      raise ArgumentError, "rates must be positive" unless from.positive? && to.positive?
      return samples.dup if from == to

      frames_in = samples.size / channels
      return [] if frames_in.zero?

      frames_out = (frames_in * to).fdiv(from).round
      output = Array.new(frames_out * channels)
      last = frames_in - 1
      frames_out.times do |frame|
        position = (frame * from).fdiv(to)
        index = position.floor
        index = last if index > last
        fraction = position - index
        following = (index < last) ? index + 1 : last
        channels.times do |channel|
          a = samples[(index * channels) + channel]
          b = samples[(following * channels) + channel]
          output[(frame * channels) + channel] = a + ((b - a) * fraction)
        end
      end
      output
    end
  end
end
