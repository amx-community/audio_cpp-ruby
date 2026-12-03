# frozen_string_literal: true

require_relative "../test_helper"
require "json"
require "open3"

# GigaAM (v4 or Multilingual-v2 RNN-T) against audiocpp_cli built from the same
# audio.cpp commit:
#   AUDIO_CPP_TEST_GIGAAM  the GGUF
#   AUDIO_CPP_TEST_ASSETS  audio.cpp's assets/resources (sample_16k.wav)
#   AUDIO_CPP_TEST_CLI     audiocpp_cli, for the parity tests
class GigaamTest < Minitest::Test
  def setup
    @model_path = env_path("AUDIO_CPP_TEST_GIGAAM")
    @wav = File.join(env_path("AUDIO_CPP_TEST_ASSETS"), "sample_16k.wav")
  end

  def cli(*args)
    stdout, stderr, status = Open3.capture3(env_path("AUDIO_CPP_TEST_CLI"), "--task", "asr", "--family", "gigaam_asr",
      "--model", @model_path, "--audio", @wav, "--backend", "cpu", "--threads", inference_threads.to_s, *args)
    assert status.success?, "audiocpp_cli failed:\n#{stdout}\n#{stderr}"
    stdout
  end

  def test_model_introspection
    AudioCpp::Model.load(@model_path) do |model|
      assert_equal "gigaam_asr", model.family
      assert model.supports?(:asr)
      assert model.supports?(:asr, :streaming)
      assert_includes model.languages, "ru"
      assert_includes model.options(:session).map(&:name), "gigaam_asr.head"
    end
  end

  def test_offline_transcript_is_byte_identical_to_the_cli
    Dir.mktmpdir do |dir|
      cli("--text-out", File.join(dir, "cli.txt"))
      expected = File.binread(File.join(dir, "cli.txt")).chomp("\n").force_encoding(Encoding::UTF_8)
      text = AudioCpp::Model.load(@model_path) do |model|
        model.session(task: :asr, threads: inference_threads) { |session| session.transcribe(@wav).text }
      end
      refute_empty expected
      assert_equal expected.b, text.b
    end
  end

  def test_offline_words_match_the_cli
    Dir.mktmpdir do |dir|
      cli("--words-out", File.join(dir, "words.json"))
      expected = JSON.parse(File.read(File.join(dir, "words.json")))
      result = AudioCpp::Model.load(@model_path) do |model|
        model.session(threads: inference_threads) { |session| session.transcribe(@wav, timestamps: true) }
      end
      assert_equal expected.map { |w| [w["word"], w["start_sample"], w["end_sample"]] },
        result.words.map { |w| [w.text, w.start_sample, w.end_sample] }
      assert_in_delta expected.last["end_sample"] / 16_000.0, result.words.last.end_seconds, 1e-9
    end
  end

  # The CLI pushes the session's preferred chunk (20 ms for GigaAM); this
  # pushes 160 ms chunks, the encoder's step with future_context_ms=160. The
  # session buffers internally, so the words must be the same.
  def test_streaming_matches_the_cli_streaming_mode
    Dir.mktmpdir do |dir|
      cli("--mode", "streaming", "--session-option", "gigaam_asr.future_context_ms=160",
        "--text-out", File.join(dir, "cli.txt"), "--words-out", File.join(dir, "words.json"))
      expected_text = File.read(File.join(dir, "cli.txt"), encoding: "UTF-8").chomp("\n")
      expected_words = JSON.parse(File.read(File.join(dir, "words.json"))).map { |w| w["word"] }

      deltas = +""
      result = AudioCpp::Model.load(@model_path) do |model|
        model.session(mode: :streaming, threads: inference_threads, options: {"gigaam_asr.future_context_ms" => 160}) do |s|
          s.stream(timestamps: true) do |stream|
            assert_equal 320, stream.chunk_frames
            AudioCpp::Audio.read(@wav).each_chunk(2560) do |chunk|
              stream.push(chunk)
              stream.each_event { |event| deltas << event.text.to_s }
            end
            stream.finish
          end
        end
      end
      assert_equal expected_text, result.text
      assert_equal expected_words, result.words.map(&:text)
      refute_empty deltas
      assert expected_text.start_with?(deltas.strip.split.first), "partial text #{deltas.inspect} does not start the transcript"
    end
  end

  def test_stream_audio_enumerator
    AudioCpp::Model.load(@model_path) do |model|
      model.session(mode: :streaming, threads: inference_threads) do |session|
        events = session.stream_audio(@wav)
        result = events.each { |_event| nil }
        assert_kind_of AudioCpp::Result, result
        refute_empty result.text
        assert_operator events.count, :>, 0
      end
    end
  end

  # Long native calls release the GVL: a Ruby thread spinning a counter keeps
  # running while another thread is inside audiocpp_session_run. With the GVL
  # held, the spinner would stall for the whole native call.
  def test_transcription_releases_the_gvl
    sample = AudioCpp::Audio.read(@wav)
    audio = AudioCpp::Audio.new(sample.samples * 4, sample_rate: sample.sample_rate)
    AudioCpp::Model.load(@model_path) do |model|
      model.session(threads: 1) do |session|
        counter = 0
        longest_stall = 0.0
        running = true
        spinner = Thread.new do
          last = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          while running
            counter += 1
            now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            longest_stall = [longest_stall, now - last].max
            last = now
          end
        end
        Thread.pass until counter.positive?
        before = counter
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        session.transcribe(audio)
        elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
        advanced = counter - before
        running = false
        spinner.join
        assert_operator elapsed, :>, 1.0, "the call was too short to tell"
        assert_operator advanced, :>, 100_000, "counter advanced only #{advanced} in #{elapsed.round(2)} s"
        assert_operator longest_stall, :<, elapsed / 3, "spinner stalled #{longest_stall.round(2)} s of #{elapsed.round(2)} s"
      end
    end
  end

  def inference_threads_share_a_model
    AudioCpp::Model.load(@model_path) do |model|
      texts = Array.new(2) do
        Thread.new { model.session(threads: 2) { |session| session.transcribe(@wav).text } }
      end.map(&:value)
      assert_equal 1, texts.uniq.size
    end
  end
end
