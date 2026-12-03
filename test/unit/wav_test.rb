# frozen_string_literal: true

require_relative "../test_helper"

class WavTest < Minitest::Test
  def pcm16_values(count, channels)
    Array.new(count * channels) { |i| ((i * 7919) % 65_536) - 32_768 }.map { |v| v / 32_768.0 }
  end

  def round_trip(audio, format)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "audio.wav")
      audio.to_wav(path, format: format)
      AudioCpp::Audio.read(path)
    end
  end

  def test_pcm16_mono_round_trip_is_exact
    audio = AudioCpp::Audio.new(pcm16_values(1000, 1), sample_rate: 16_000)
    assert_equal audio, round_trip(audio, :pcm16)
  end

  def test_pcm16_stereo_round_trip_is_exact
    audio = AudioCpp::Audio.new(pcm16_values(500, 2), sample_rate: 44_100, channels: 2)
    back = round_trip(audio, :pcm16)
    assert_equal 2, back.channels
    assert_equal 44_100, back.sample_rate
    assert_equal audio, back
  end

  def test_float32_round_trip_is_exact_for_float32_values
    values = Array.new(800) { |i| [Math.sin(i * 0.01) * 0.9].pack("e").unpack1("e") }
    audio = AudioCpp::Audio.new(values, sample_rate: 24_000, channels: 2)
    assert_equal audio, round_trip(audio, :float32)
  end

  def test_pcm16_clamps_out_of_range_samples
    back = round_trip(AudioCpp::Audio.new([2.0, -2.0, 1.0, -1.0], sample_rate: 8000), :pcm16)
    assert_equal [32_767, -32_768, 32_767, -32_768].map { |v| v / 32_768.0 }, back.samples
  end

  def test_header_fields
    bytes = AudioCpp::WAV.encode(AudioCpp::Audio.new([0.0] * 10, sample_rate: 16_000))
    assert_equal "RIFF", bytes[0, 4]
    assert_equal bytes.bytesize - 8, bytes[4, 4].unpack1("V")
    assert_equal "WAVE", bytes[8, 4]
    tag, channels, rate, byte_rate, align, bits = bytes[20, 16].unpack("vvVVvv")
    assert_equal [1, 1, 16_000, 32_000, 2, 16], [tag, channels, rate, byte_rate, align, bits]
  end

  def test_float32_header_has_fact_chunk
    bytes = AudioCpp::WAV.encode(AudioCpp::Audio.new([0.0] * 6, sample_rate: 16_000, channels: 2), format: :float32)
    assert_includes bytes, "fact"
    assert_equal 3, bytes[20, 2].unpack1("v")
  end

  def test_skips_unknown_chunks_and_odd_padding
    data = [100, -100].pack("s<*")
    fmt = [1, 1, 8000, 16_000, 2, 16].pack("vvVVvv")
    list = "LIST" + [3].pack("V") + "abc" + "\0"
    body = "WAVE" + "fmt " + [fmt.bytesize].pack("V") + fmt + list + "data" + [data.bytesize].pack("V") + data
    audio = AudioCpp::WAV.parse("RIFF" + [body.bytesize].pack("V") + body)
    assert_equal [100 / 32_768.0, -100 / 32_768.0], audio.samples
  end

  def test_streamed_wav_with_zero_data_size
    data = [1, 2, 3].pack("s<*")
    fmt = [1, 1, 8000, 16_000, 2, 16].pack("vvVVvv")
    bytes = "RIFF" + [0].pack("V") + "WAVE" + "fmt " + [16].pack("V") + fmt + "data" + [0].pack("V") + data
    assert_equal 3, AudioCpp::WAV.parse(bytes).frames
  end

  def test_extensible_pcm16
    fmt = [0xFFFE, 1, 16_000, 32_000, 2, 16, 22, 16, 4].pack("vvVVvvvvV") + [1].pack("v") + ("\0" * 14)
    data = [16_384].pack("s<")
    body = "WAVE" + "fmt " + [fmt.bytesize].pack("V") + fmt + "data" + [2].pack("V") + data
    assert_equal [0.5], AudioCpp::WAV.parse("RIFF" + [body.bytesize].pack("V") + body).samples
  end

  def test_unsupported_encodings
    fmt = [1, 1, 8000, 8000, 1, 8].pack("vvVVvv")
    body = "WAVE" + "fmt " + [16].pack("V") + fmt + "data" + [1].pack("V") + "\x80" + "\0"
    error = assert_raises(AudioCpp::UnsupportedFormatError) { AudioCpp::WAV.parse("RIFF" + [body.bytesize].pack("V") + body) }
    assert_match(/ffmpeg/, error.message)
    assert_raises(AudioCpp::UnsupportedFormatError) { AudioCpp::WAV.parse("ID3 not a wav file at all") }
  end
end
