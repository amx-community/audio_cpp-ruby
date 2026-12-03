# frozen_string_literal: true

require_relative "../test_helper"

class ResamplerTest < Minitest::Test
  def test_same_rate_is_a_copy
    samples = [0.1, 0.2]
    out = AudioCpp::Resampler.linear(samples, from: 16_000, to: 16_000)
    assert_equal samples, out
    refute_same samples, out
  end

  def test_length_follows_the_rate_ratio
    assert_equal 16_000, AudioCpp::Resampler.linear([0.0] * 48_000, from: 48_000, to: 16_000).size
    assert_equal 16_000, AudioCpp::Resampler.linear([0.0] * 24_000, from: 24_000, to: 16_000).size
    assert_equal 16_000, AudioCpp::Resampler.linear([0.0] * 8_000, from: 8_000, to: 16_000).size
    assert_equal 147, AudioCpp::Resampler.linear([0.0] * 441, from: 44_100, to: 14_700).size
  end

  def test_upsampling_interpolates_linearly
    assert_equal [0.0, 0.5, 1.0, 1.0], AudioCpp::Resampler.linear([0.0, 1.0], from: 8_000, to: 16_000)
  end

  def test_a_ramp_stays_a_ramp
    ramp = Array.new(4800) { |i| i / 4800.0 }
    out = AudioCpp::Resampler.linear(ramp, from: 48_000, to: 16_000)
    out.each_with_index { |value, i| assert_in_delta i * 3 / 4800.0, value, 1e-12 }
  end

  def test_stereo_channels_stay_apart
    stereo = [0.0, 1.0] * 100
    out = AudioCpp::Resampler.linear(stereo, from: 32_000, to: 16_000, channels: 2)
    assert_equal 100, out.size
    assert_equal [0.0, 1.0] * 50, out
  end

  def test_sine_keeps_its_frequency
    audio = AudioCpp::Audio.new(sine(seconds: 1.0, rate: 48_000, hz: 300.0), sample_rate: 48_000)
    out = audio.resample(16_000)
    expected = sine(seconds: 1.0, rate: 16_000, hz: 300.0)
    error = out.samples.zip(expected).map { |a, b| (a - b).abs }.max
    assert_operator error, :<, 1e-3
  end

  def test_empty_input
    assert_equal [], AudioCpp::Resampler.linear([], from: 44_100, to: 16_000)
  end
end
