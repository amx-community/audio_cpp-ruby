# frozen_string_literal: true

require_relative "audio_cpp/version"
require_relative "audio_cpp/errors"
require_relative "audio_cpp/library_path"
require_relative "audio_cpp/native"
require_relative "audio_cpp/handle"
require_relative "audio_cpp/audio"
require_relative "audio_cpp/resampler"
require_relative "audio_cpp/wav"
require_relative "audio_cpp/registry"
require_relative "audio_cpp/request"
require_relative "audio_cpp/result"
require_relative "audio_cpp/model"
require_relative "audio_cpp/session"
require_relative "audio_cpp/stream"
require_relative "audio_cpp/speakers"
require_relative "audio_cpp/models"

# Ruby bindings to audio.cpp's C API (include/audiocpp.h): speech recognition,
# diarization, text to speech and more, in-process.
module AudioCpp
  LOG_LEVELS = %i[debug info warn error].freeze

  class << self
    # audio.cpp's own build version, e.g. "0.9.7".
    def version
      Native.utf8(Native.audiocpp_build_version)
    end

    # The library's C ABI version as "major.minor.patch".
    def abi_version
      packed = Native.audiocpp_abi_version
      [packed >> 16, (packed >> 8) & 0xff, packed & 0xff].join(".")
    end

    # Model families compiled into the library ("gigaam_asr", "kokoro_tts", ...).
    def families
      @families ||= Registry.families.freeze
    end

    # Task tokens the library knows ("asr", "tts", "diar", ...).
    def tasks
      @tasks ||= Array.new(Native.audiocpp_task_count) { |index| Native.utf8(Native.audiocpp_task_name(index)) }.freeze
    end

    # The library's token for a model-spec task name ("music" -> "gen"), or nil.
    def task_from_spec_name(name)
      Native.utf8(Native.audiocpp_task_from_spec_name(name.to_s))
    end

    # @api private
    def validate_task(task)
      task = task.to_s
      return task if tasks.include?(task)

      raise ArgumentError, "unknown task #{task.inspect}; this library knows #{tasks.join(", ")}"
    end

    # Where the library was loaded from.
    def library_path
      Native::LIBRARY
    end

    # How the gem built the library ({"commit" => ..., "models" => ...}), read
    # from BUILD_INFO next to it; nil for a library from elsewhere.
    def build_info
      path = File.join(File.dirname(library_path), "BUILD_INFO")
      return nil unless File.file?(path)

      File.readlines(path, chomp: true).to_h { |line| line.split("=", 2) }
    end

    # The Silero VAD weights installed next to the library by the gem build,
    # or nil. Some families take it as an option, e.g.
    # `"gigaam_asr.vad_model_path" => AudioCpp.silero_vad_path`.
    def silero_vad_path
      path = File.join(File.dirname(library_path), "assets", "framework", "models", "silero_vad",
        "silero_vad_16k.safetensors")
      File.file?(path) ? path : nil
    end

    # Routes the engine's log lines (normally printed to stderr) to the block,
    # as `level, message` with level one of :debug, :info, :warn, :error.
    # Lines below `level:` are dropped. `on_log` without a block restores stderr.
    #
    # The block may run on a thread the engine owns; keep it short and do not
    # call back into AudioCpp from it.
    def on_log(level: :warn, &block)
      raise ArgumentError, "level must be one of #{LOG_LEVELS.join(", ")}" unless LOG_LEVELS.include?(level)

      @log_callback = block && log_callback(LOG_LEVELS.index(level), block)
      Native.audiocpp_log_set(@log_callback, nil)
      nil
    end

    # Drops every engine log line.
    def silence_logs
      on_log(level: :error) {}
    end

    private

    def log_callback(minimum, block)
      passing = false
      proc do |level, text|
        # :cont continues the previous line and follows its fate.
        passing = LOG_LEVELS.index(level).to_i >= minimum unless level == :cont
        block.call(level, Native.utf8(text)) if passing && level != :none
      end
    end
  end
end
