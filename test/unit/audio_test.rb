# frozen_string_literal: true

require_relative "../test_helper"

class AudioTest < Minitest::Test
  def test_frames_and_duration
    audio = AudioCpp::Audio.new([0.0] * 32_000, sample_rate: 16_000, channels: 2)
    assert_equal 16_000, audio.frames
    assert_in_delta 1.0, audio.duration
    assert_predicate audio, :frozen?
    assert_predicate audio.samples, :frozen?
  end

  def test_validates_its_arguments
    assert_raises(ArgumentError) { AudioCpp::Audio.new([0.0] * 3, sample_rate: 16_000, channels: 2) }
    assert_raises(ArgumentError) { AudioCpp::Audio.new([0.0], sample_rate: 0) }
    assert_raises(ArgumentError) { AudioCpp::Audio.new("pcm", sample_rate: 16_000) }
  end

  def test_mono_averages_channels
    audio = AudioCpp::Audio.new([1.0, 0.0, 0.5, 0.5], sample_rate: 8_000, channels: 2)
    assert_equal [0.5, 0.5], audio.mono.samples
  end

  def test_to_asr_input_is_mono_16k
    audio = AudioCpp::Audio.new([0.2, 0.4] * 48_000, sample_rate: 48_000, channels: 2).to_asr_input
    assert_equal 1, audio.channels
    assert_equal 16_000, audio.sample_rate
    assert_equal 16_000, audio.frames
    audio.samples.each { |value| assert_in_delta 0.3, value, 1e-12 }
  end

  def test_each_chunk
    audio = AudioCpp::Audio.new((1..10).map(&:to_f), sample_rate: 16_000)
    chunks = audio.each_chunk(4).map(&:samples)
    assert_equal [[1.0, 2.0, 3.0, 4.0], [5.0, 6.0, 7.0, 8.0], [9.0, 10.0]], chunks
  end

  def test_coerce
    samples = [0.0] * 10
    assert_equal 16_000, AudioCpp::Audio.coerce(samples).sample_rate
    audio = AudioCpp::Audio.new(samples, sample_rate: 8_000)
    assert_same audio, AudioCpp::Audio.coerce(audio)
    assert_raises(ArgumentError) { AudioCpp::Audio.coerce(42) }
    Dir.mktmpdir do |dir|
      path = File.join(dir, "a.wav")
      audio.to_wav(path)
      assert_equal audio, AudioCpp::Audio.coerce(path)
    end
  end
end
