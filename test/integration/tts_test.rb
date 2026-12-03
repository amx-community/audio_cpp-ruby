# frozen_string_literal: true

require_relative "../test_helper"

# GigaEdge TTS (Russian):
#   AUDIO_CPP_TEST_TTS  the GGUF
class TtsTest < Minitest::Test
  SENTENCE = "Встреча назначена на двадцать пятое ноября, в половине третьего."

  def setup
    @model_path = env_path("AUDIO_CPP_TEST_TTS")
  end

  def test_synthesizes_a_russian_sentence_and_writes_a_readable_wav
    audio = AudioCpp::Model.load(@model_path) do |model|
      assert model.supports?(:tts)
      model.session(threads: inference_threads) do |session|
        session.synthesize(SENTENCE, voice: "voice_2", options: {"seed" => 1234})
      end
    end
    assert_equal 1, audio.channels
    assert_operator audio.sample_rate, :>=, 16_000
    # About 63 characters of Russian: plausibly 2.5 to 12 seconds of speech.
    assert_operator audio.duration, :>, 2.5
    assert_operator audio.duration, :<, 12.0
    assert_operator audio.samples.map(&:abs).max, :>, 0.05

    Dir.mktmpdir do |dir|
      path = audio.to_wav(File.join(dir, "speech.wav"))
      back = AudioCpp::Audio.read(path)
      assert_equal audio.frames, back.frames
      assert_equal audio.sample_rate, back.sample_rate
      float_path = audio.to_wav(File.join(dir, "speech-f32.wav"), format: :float32)
      assert_equal audio.samples.pack("e*"), AudioCpp::Audio.read(float_path).samples.pack("e*")
    end
  end

  def test_unknown_voice_raises_with_detail
    AudioCpp::Model.load(@model_path) do |model|
      model.session(threads: inference_threads) do |session|
        error = assert_raises(AudioCpp::Error) { session.synthesize("Привет.", voice: "voice_9") }
        assert_match(/voice_9/, error.detail)
      end
    end
  end
end
