# frozen_string_literal: true

require_relative "../test_helper"

# Silero VAD ships with audio.cpp and is installed next to the library by the
# gem build, so this exercises Model, Session and Stream without a download.
class VadModelTest < Minitest::Test
  def setup
    @vad = AudioCpp.silero_vad_path
    skip "no bundled Silero VAD next to #{AudioCpp.library_path}" unless @vad
  end

  def vad_dir
    File.dirname(@vad)
  end

  def test_model_lifecycle_and_introspection
    AudioCpp::Model.load(vad_dir) do |model|
      assert_equal "silero_vad", model.family
      assert model.supports?(:vad)
      assert model.supports?("vad", "streaming")
      refute model.supports?(:tts)
      assert_equal ["vad"], model.tasks
      assert_kind_of Array, model.options(:session)
      assert_raises(ArgumentError) { model.supports?("diarization") }
      assert_raises(ArgumentError) { model.supports?("vad", "batch") }
    end
  end

  def test_offline_run_returns_a_result
    AudioCpp::Model.load(vad_dir) do |model|
      model.session(threads: 1) do |session|
        assert_equal "vad", session.task
        result = session.run(audio: sine(seconds: 1.0))
        assert_kind_of AudioCpp::Result, result
      end
    end
  end

  def test_streaming_events_and_finish
    AudioCpp::Model.load(vad_dir) do |model|
      model.session(mode: :streaming, threads: 1) do |session|
        # Silero takes exactly its preferred chunk (512 samples) per push, the
        # last one included, so the clip is a whole number of chunks.
        audio = AudioCpp::Audio.new(sine(seconds: 1.024) + Array.new(16_384, 0.0), sample_rate: 16_000)
        events = []
        result = session.stream_audio(audio) { |event| events << event }
        assert_kind_of AudioCpp::Result, result
        assert(events.all?(AudioCpp::Event))

        enum = session.stream_audio(audio)
        assert_kind_of Enumerator, enum
        assert_kind_of AudioCpp::Result, enum.each { |_event| nil }
      end
    end
  end

  def test_offline_session_refuses_streaming
    AudioCpp::Model.load(vad_dir) do |model|
      model.session(threads: 1) do |session|
        assert_raises(AudioCpp::Error) { session.stream { |s| s.push(sine(seconds: 0.1)) } }
      end
    end
  end

  def test_out_of_order_close_and_gc_stress
    model = AudioCpp::Model.load(vad_dir)
    session = model.session(threads: 1)
    model.close
    model.close
    assert_kind_of AudioCpp::Result, session.run(audio: sine(seconds: 0.5))
    session.close
    session.close
    assert_raises(AudioCpp::ClosedError) { session.run(audio: sine(seconds: 0.5)) }
    assert_raises(AudioCpp::ClosedError) { model.family }

    GC.stress = true
    begin
      3.times { AudioCpp::Model.load(vad_dir).session(threads: 1) }
    ensure
      GC.stress = false
    end
    GC.start(full_mark: true, immediate_sweep: true)
  end
end
