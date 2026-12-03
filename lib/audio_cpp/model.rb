# frozen_string_literal: true

require "etc"
require "ffi"
require "monitor"

module AudioCpp
  # A loaded model file (GGUF, safetensors package, ...). Load once and keep it:
  # sessions are cheap next to loading.
  #
  #   AudioCpp::Model.load("gigaam-v4-rnnt-q8_0.gguf") do |model|
  #     model.family     # => "gigaam_asr"
  #     model.session { |s| puts s.transcribe("speech.wav").text }
  #   end
  #
  # Threads: the C API only promises that separate handles may be used
  # concurrently. Two sessions of one model running at the same time is not
  # promised (audio.cpp's own server runs one request per loaded model unless a
  # family declares more), so every Session of a Model takes the Model's lock
  # for each native call. Sharing one Model across threads is therefore safe
  # but serial; load one Model per worker for parallel inference.
  class Model
    # What a model declares about one of its options.
    OptionInfo = Struct.new(:name, :value_name, :description, :default, :min, :max, :required,
      keyword_init: true) do
      def required?
        required
      end
    end

    MODES = %w[offline streaming].freeze

    # Loads `path`. `family:` skips identification from the path (audiocpp_cli's
    # --family); `config:`, `weight:` and `spec_override:` map to --config,
    # --weight and --model-spec-override; `options:` to --load-option.
    #
    # With a block, yields the model, closes it afterwards and returns the
    # block's value.
    def self.load(path, family: nil, config: nil, weight: nil, spec_override: nil, options: {})
      model = new(path.to_s, family: family, config: config, weight: weight, spec_override: spec_override,
        options: options)
      return model unless block_given?

      begin
        yield model
      ensure
        model.close
      end
    end

    attr_reader :path

    def initialize(path, family: nil, config: nil, weight: nil, spec_override: nil, options: {})
      raise ArgumentError, "no model at #{path}" unless File.exist?(path)

      @path = path
      @lock = Monitor.new
      selection = {family_hint: family, config_id: config, weight_id: weight, model_spec_override: spec_override}
      @handle = Handle.new(load_model(path, selection, options), Native.method(:audiocpp_model_free))
    end

    def family
      synchronize { Native.utf8(Native.audiocpp_model_family(pointer)) }
    end

    def description
      synchronize { Native.utf8(Native.audiocpp_model_description(pointer)) }
    end

    # Language codes the model declares (may be empty).
    def languages
      out = FFI::MemoryPointer.new(:pointer)
      synchronize do
        Array.new(Native.audiocpp_model_language_count(pointer)) do |index|
          Native.check!(Native.audiocpp_model_language(pointer, index, out), "audiocpp_model_language")
          Native.read_string(out)
        end
      end
    end

    # Whether the model can run `task` ("asr", "tts", "diar", ...; see
    # AudioCpp.tasks) in `mode` ("offline" or "streaming"). Unlike the C call,
    # an unknown task or mode raises instead of answering false.
    def supports?(task, mode = "offline")
      task = AudioCpp.validate_task(task)
      mode = Model.validate_mode(mode)
      synchronize { Native.audiocpp_model_supports(pointer, task, mode) == 1 }
    end

    # The tasks this model runs in `mode`.
    def tasks(mode = "offline")
      AudioCpp.tasks.select { |task| supports?(task, mode) }
    end

    def timestamps?
      synchronize { Native.audiocpp_model_supports_timestamps(pointer) == 1 }
    end

    def speaker_reference?
      synchronize { Native.audiocpp_model_supports_speaker_reference(pointer) == 1 }
    end

    def style_condition?
      synchronize { Native.audiocpp_model_supports_style_condition(pointer) == 1 }
    end

    # The options the model declares for `scope`: :request (per run), :session
    # (fixed when a session is created) or :load. Returns OptionInfo structs.
    def options(scope = :request)
      outs = Array.new(6) { FFI::MemoryPointer.new(:pointer) }
      required = FFI::MemoryPointer.new(:int)
      synchronize do
        Array.new(Native.audiocpp_model_option_count(pointer, scope)) do |index|
          Native.check!(Native.audiocpp_model_option(pointer, scope, index, *outs, required), "audiocpp_model_option")
          name, value_name, description, default, min, max = outs.map { |out| Native.read_string(out) }
          OptionInfo.new(name: name, value_name: value_name, description: description, default: default, min: min,
            max: max, required: required.read_int == 1)
        end
      end
    end

    # Opens a Session. `task:` defaults to the model's only task (an error if it
    # has several); `options:` are session options (--session-option), e.g.
    # `{"gigaam_asr.head" => "raw"}`. `backend:` is "cpu", "metal", "cuda",
    # "vulkan", ... or "best"; `threads:` defaults to the number of processors.
    #
    # With a block, yields the session, closes it afterwards and returns the
    # block's value.
    def session(task: nil, mode: "offline", backend: "cpu", device: 0, threads: nil, impl: nil, options: {}, &block)
      Session.open(self, task: task || default_task(mode), mode: Model.validate_mode(mode), backend: backend.to_s,
        device: device, threads: threads || Etc.nprocessors, impl: impl, options: options, &block)
    end

    # Frees the model. Sessions created from it keep working (they hold the
    # model internally). Safe to call twice.
    def close
      synchronize { @handle.close }
    end

    def closed?
      @handle.closed?
    end

    def inspect
      return "#<#{self.class.name} closed>" if closed?

      "#<#{self.class.name} #{family} #{path}>"
    end

    # @api private
    def pointer
      @handle.pointer
    end

    # @api private: serialises native calls on this model and its sessions.
    def synchronize(&block)
      @lock.synchronize(&block)
    end

    def self.validate_mode(mode)
      mode = mode.to_s
      return mode if MODES.include?(mode)

      raise ArgumentError, "unknown mode #{mode.inspect}; expected one of #{MODES.join(", ")}"
    end

    private

    def default_task(mode)
      candidates = tasks(mode)
      return candidates.first if candidates.size == 1

      raise ArgumentError, "#{family} runs no task in #{mode} mode" if candidates.empty?

      raise ArgumentError, "#{family} runs several tasks (#{candidates.join(", ")}); pass task:"
    end

    def load_model(path, selection, options)
      family = selection[:family_hint]
      raise UnsupportedFamilyError, missing_family_message(family) if family && !AudioCpp.families.include?(family.to_s)

      call_load(path, selection, options)
    rescue ModelLoadError => e
      raise unless e.detail.to_s.include?("no registered model loader")

      raise ModelLoadError.new("#{e.message}. #{unrecognized_file_hint}", operation: e.operation, status: e.status,
        status_name: e.status_name, detail: e.detail)
    end

    def missing_family_message(family)
      "family #{family} is not in this build of libaudiocpp (#{AudioCpp.families.size} families: " \
        "#{AudioCpp.families.join(", ")}). Reinstall the gem with AUDIOCPP_MODELS=full, or with " \
        "AUDIOCPP_MODELS=#{[built_models, family].compact.join(",")}"
    end

    def unrecognized_file_hint
      "No family in this build recognized the file. If it belongs to one that is not built in " \
        "(this build has #{AudioCpp.families.join(", ")}), reinstall the gem with AUDIOCPP_MODELS=full " \
        "or a list that names it, or pass family:"
    end

    def built_models
      models = AudioCpp.build_info&.fetch("models", nil)
      models unless models.nil? || %w[full core].include?(models)
    end

    def call_load(path, selection, options)
      Registry.open do |registry|
        Options.open(options) do |options_pointer|
          strings = selection.transform_values { |value| value && FFI::MemoryPointer.from_string(value.to_s) }
          config = Native::ModelConfig.new
          strings.each { |field, string| config[field] = string || FFI::Pointer::NULL }
          out = FFI::MemoryPointer.new(:pointer)
          status = Native.audiocpp_model_load(registry, path, config, options_pointer, out)
          Native.check!(status, "audiocpp_model_load #{File.basename(path)}")
          out.read_pointer
        end
      end
    end
  end
end
