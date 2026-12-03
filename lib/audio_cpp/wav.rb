# frozen_string_literal: true

module AudioCpp
  # Minimal RIFF/WAVE reader and writer: 16-bit PCM and 32-bit IEEE float,
  # any channel count. Other encodings raise UnsupportedFormatError; convert
  # them with ffmpeg outside the gem.
  module WAV
    PCM = 1
    IEEE_FLOAT = 3
    EXTENSIBLE = 0xFFFE
    PCM16_SCALE = 32_768.0

    module_function

    def read(path)
      parse(File.binread(path), source: path)
    end

    # Parses WAV bytes (a binary String).
    def parse(bytes, source: "WAV data")
      bytes = bytes.b
      unless bytes.byteslice(0, 4) == "RIFF" && bytes.byteslice(8, 4) == "WAVE"
        raise UnsupportedFormatError, "#{source} is not a RIFF/WAVE file"
      end

      format = nil
      data = nil
      offset = 12
      while offset + 8 <= bytes.bytesize
        id = bytes.byteslice(offset, 4)
        size = bytes.byteslice(offset + 4, 4).unpack1("V")
        body_start = offset + 8
        # Streamed WAVs (ffmpeg to a pipe) leave the data size at 0 or 0xFFFFFFFF.
        size = bytes.bytesize - body_start if id == "data" && (size.zero? || body_start + size > bytes.bytesize)
        body = bytes.byteslice(body_start, size)
        case id
        when "fmt " then format = parse_format(body, source)
        when "data" then data = body
        end
        offset = body_start + size + (size & 1)
      end
      raise UnsupportedFormatError, "#{source} has no fmt chunk" unless format
      raise UnsupportedFormatError, "#{source} has no data chunk" unless data

      Audio.new(decode(data, format), sample_rate: format[:sample_rate], channels: format[:channels])
    end

    # Writes `audio` as 16-bit PCM (`format: :pcm16`) or 32-bit float (`:float32`).
    def write(path, audio, format: :pcm16)
      File.binwrite(path, encode(audio, format: format))
      path
    end

    # The WAV file as a binary String.
    def encode(audio, format: :pcm16)
      case format
      when :pcm16
        data = audio.samples.map { |s| (s * PCM16_SCALE).round.clamp(-32_768, 32_767) }.pack("s<*")
        header(audio, PCM, 16, data.bytesize) + data
      when :float32
        data = audio.samples.pack("e*")
        header(audio, IEEE_FLOAT, 32, data.bytesize) + data
      else
        raise ArgumentError, "format must be :pcm16 or :float32, got #{format.inspect}"
      end
    end

    def parse_format(body, source)
      raise UnsupportedFormatError, "#{source} has a truncated fmt chunk" if body.nil? || body.bytesize < 16

      tag, channels, sample_rate, _byte_rate, _block_align, bits = body.unpack("vvVVvv")
      tag = body.byteslice(24, 2).unpack1("v") if tag == EXTENSIBLE && body.bytesize >= 26
      supported = (tag == PCM && bits == 16) || (tag == IEEE_FLOAT && bits == 32)
      unless supported
        raise UnsupportedFormatError,
          "#{source}: only 16-bit PCM and 32-bit float WAV are read (format #{tag}, #{bits} bits); " \
          "convert with `ffmpeg -i input -c:a pcm_s16le output.wav`"
      end
      raise UnsupportedFormatError, "#{source} declares no channels" if channels.zero?

      {tag: tag, channels: channels, sample_rate: sample_rate}
    end

    def decode(data, format)
      if format[:tag] == PCM
        usable = data.bytesize - (data.bytesize % (2 * format[:channels]))
        data.byteslice(0, usable).unpack("s<*").map { |v| v / PCM16_SCALE }
      else
        usable = data.bytesize - (data.bytesize % (4 * format[:channels]))
        data.byteslice(0, usable).unpack("e*")
      end
    end

    def header(audio, tag, bits, data_bytes)
      block_align = audio.channels * bits / 8
      fmt = [tag, audio.channels, audio.sample_rate, audio.sample_rate * block_align, block_align, bits].pack("vvVVvv")
      chunks = +""
      if tag == IEEE_FLOAT
        # Non-PCM formats carry cbSize and a fact chunk with the frame count.
        fmt << [0].pack("v")
        chunks << "fact" << [4, audio.frames].pack("VV")
      end
      riff_size = 4 + (8 + fmt.bytesize) + chunks.bytesize + 8 + data_bytes
      "RIFF".b + [riff_size].pack("V") + "WAVE" + "fmt " + [fmt.bytesize].pack("V") + fmt + chunks + "data" +
        [data_bytes].pack("V")
    end

    private_class_method :parse_format, :decode, :header
  end
end
