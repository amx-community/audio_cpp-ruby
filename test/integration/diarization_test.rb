# frozen_string_literal: true

require_relative "../test_helper"

# Nemotron 3 Diarization on audio.cpp's four-speaker clip:
#   AUDIO_CPP_TEST_DIAR    the GGUF
#   AUDIO_CPP_TEST_ASSETS  audio.cpp's assets/resources (four_speaker_short.wav)
class DiarizationTest < Minitest::Test
  def setup
    @model_path = env_path("AUDIO_CPP_TEST_DIAR")
    @wav = File.join(env_path("AUDIO_CPP_TEST_ASSETS"), "four_speaker_short.wav")
    skip "#{@wav} is missing" unless File.exist?(@wav)
  end

  def test_offline_finds_several_speakers
    # A 24 kHz file: #diarize converts it to the 16 kHz the model takes.
    audio = AudioCpp::Audio.read(@wav)
    assert_equal 24_000, audio.sample_rate
    result = AudioCpp::Model.load(@model_path) do |model|
      model.session(task: :diar, threads: inference_threads) { |session| session.diarize(audio) }
    end
    assert_operator result.speakers.size, :>=, 2
    result.speaker_turns.each do |turn|
      assert_operator turn.start_seconds, :>=, 0
      assert_operator turn.end_seconds, :<=, audio.duration + 0.5
      assert_operator turn.end_sample, :>, turn.start_sample
      assert_equal 16_000, turn.sample_rate
    end
  end

  def test_streaming_gives_the_same_turns_as_offline
    audio = AudioCpp::Audio.read(@wav).to_asr_input
    AudioCpp::Model.load(@model_path) do |model|
      offline = model.session(threads: inference_threads) { |session| session.diarize(audio) }
      streamed = model.session(mode: :streaming, threads: inference_threads) { |session| session.stream_audio(audio) {} }
      assert_equal offline.speaker_turns.map { |t| [t.speaker, t.start_sample, t.end_sample] },
        streamed.speaker_turns.map { |t| [t.speaker, t.start_sample, t.end_sample] }
    end
  end
end
