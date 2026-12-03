# frozen_string_literal: true

# AUDIO_CPP_TEST_INSTALLED=1 tests the installed gem instead of this checkout.
$LOAD_PATH.unshift File.expand_path("../lib", __dir__) unless ENV["AUDIO_CPP_TEST_INSTALLED"]

require "minitest/autorun"
require "tmpdir"
require "audio_cpp"

module AudioCppTestHelpers
  # Path from ENV, or skip the test with the variable's name.
  def env_path(name)
    path = ENV[name]
    skip "set #{name} to run this test" if path.nil? || path.empty?
    raise "#{name}=#{path} does not exist" unless File.exist?(path)

    path
  end

  def inference_threads
    Integer(ENV.fetch("AUDIO_CPP_TEST_THREADS", "4"))
  end

  def sine(seconds:, rate: 16_000, hz: 440.0, amplitude: 0.5)
    Array.new((seconds * rate).round) { |i| amplitude * Math.sin(2 * Math::PI * hz * i / rate) }
  end
end

Minitest::Test.include(AudioCppTestHelpers)

# Engine log lines would bury the test output.
AudioCpp.silence_logs unless ENV["AUDIO_CPP_TEST_LOGS"]
