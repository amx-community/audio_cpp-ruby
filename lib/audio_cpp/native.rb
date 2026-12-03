# frozen_string_literal: true

require "ffi"

module AudioCpp
  # Raw bindings to include/audiocpp.h, one attach_function per entry point,
  # with the header's enums and structs. Nothing here frees anything for you;
  # the classes in AudioCpp (Model, Session, ...) do that.
  #
  # Calls that can run for a long time (loading, running, streaming) are
  # attached with `blocking: true`, so they release the GVL and other Ruby
  # threads keep running meanwhile.
  module Native
    extend FFI::Library

    LIBRARY = LibraryPath.resolve
    begin
      ffi_lib LIBRARY
    rescue LoadError => e
      raise LibraryError, <<~MSG.chomp
        could not load libaudiocpp (tried #{LIBRARY}): #{e.message}
        Reinstall the gem so it builds the library, or set AUDIOCPP_LIB to a libaudiocpp built with -DAUDIOCPP_BUILD_C_API=ON.
      MSG
    end

    # ---- Versioning -------------------------------------------------------

    attach_function :audiocpp_abi_version, [], :uint32

    # Raises AbiMismatchError unless the loaded library has this gem's ABI
    # major and at least ABI_MIN_MINOR (docs/c_api.md, "Versioning").
    def self.check_abi!(version = audiocpp_abi_version)
      major = version >> 16
      minor = (version >> 8) & 0xff
      return version if major == ABI_MAJOR && minor >= ABI_MIN_MINOR

      raise AbiMismatchError,
        "#{LIBRARY} has C ABI #{major}.#{minor}.#{version & 0xff}; " \
        "audio_cpp #{VERSION} needs #{ABI_MAJOR}.#{ABI_MIN_MINOR} or a later #{ABI_MAJOR}.x"
    end
    check_abi!

    attach_function :audiocpp_build_version, [], :string

    # ---- Status and errors ------------------------------------------------

    Status = enum(:audiocpp_status, [
      :ok, 0,
      :invalid_argument, 1,
      :unsupported_family, 2,
      :load_failed, 3,
      :runtime, 4,
      :out_of_memory, 5,
      :out_of_range, 6,
      :not_available, 7
    ])

    attach_function :audiocpp_last_error, [], :string
    attach_function :audiocpp_status_string, [:audiocpp_status], :string

    # ---- Logging ----------------------------------------------------------

    LogLevel = enum(:audiocpp_log_level, [
      :none, 0,
      :debug, 1,
      :info, 2,
      :warn, 3,
      :error, 4,
      :cont, 5
    ])

    callback :audiocpp_log_callback, [:audiocpp_log_level, :string, :pointer], :void
    attach_function :audiocpp_log_set, [:audiocpp_log_callback, :pointer], :void

    # ---- Options ----------------------------------------------------------

    attach_function :audiocpp_options_create, [], :pointer
    attach_function :audiocpp_options_set, [:pointer, :string, :string], :audiocpp_status
    attach_function :audiocpp_options_free, [:pointer], :void

    # ---- Registry ---------------------------------------------------------

    attach_function :audiocpp_registry_create, [:string, :pointer], :audiocpp_status, blocking: true
    attach_function :audiocpp_registry_free, [:pointer], :void
    attach_function :audiocpp_registry_family_count, [:pointer], :size_t
    attach_function :audiocpp_registry_family, [:pointer, :size_t, :pointer], :audiocpp_status

    # ---- Task vocabulary --------------------------------------------------

    attach_function :audiocpp_task_count, [], :size_t
    attach_function :audiocpp_task_name, [:size_t], :string
    attach_function :audiocpp_task_from_spec_name, [:string], :string

    # ---- Model ------------------------------------------------------------

    class ModelConfig < FFI::Struct
      layout :family_hint, :pointer,
        :config_id, :pointer,
        :weight_id, :pointer,
        :model_spec_override, :pointer
    end

    attach_function :audiocpp_model_load,
      [:pointer, :string, ModelConfig.by_ref, :pointer, :pointer], :audiocpp_status, blocking: true
    attach_function :audiocpp_model_free, [:pointer], :void
    attach_function :audiocpp_model_family, [:pointer], :string
    attach_function :audiocpp_model_description, [:pointer], :string
    attach_function :audiocpp_model_supports, [:pointer, :string, :string], :int
    attach_function :audiocpp_model_supports_timestamps, [:pointer], :int
    attach_function :audiocpp_model_supports_speaker_reference, [:pointer], :int
    attach_function :audiocpp_model_supports_style_condition, [:pointer], :int
    attach_function :audiocpp_model_language_count, [:pointer], :size_t
    attach_function :audiocpp_model_language, [:pointer, :size_t, :pointer], :audiocpp_status

    OptionScope = enum(:audiocpp_option_scope, [
      :request, 0,
      :session, 1,
      :load, 2
    ])

    attach_function :audiocpp_model_option_count, [:pointer, :audiocpp_option_scope], :size_t
    attach_function :audiocpp_model_option,
      [:pointer, :audiocpp_option_scope, :size_t, :pointer, :pointer, :pointer, :pointer, :pointer, :pointer, :pointer],
      :audiocpp_status

    # ---- Session ----------------------------------------------------------

    class BackendConfig < FFI::Struct
      layout :backend, :pointer,
        :device, :int,
        :threads, :int
    end

    attach_function :audiocpp_session_create,
      [:pointer, :string, :string, BackendConfig.by_ref, :pointer, :pointer], :audiocpp_status, blocking: true
    attach_function :audiocpp_session_create_with_impl,
      [:pointer, :string, :string, BackendConfig.by_ref, :string, :pointer, :pointer], :audiocpp_status, blocking: true
    attach_function :audiocpp_session_free, [:pointer], :void
    attach_function :audiocpp_session_family, [:pointer], :string
    attach_function :audiocpp_session_prepare, [:pointer, :pointer], :audiocpp_status, blocking: true
    attach_function :audiocpp_session_run, [:pointer, :pointer, :pointer], :audiocpp_status, blocking: true

    # ---- Request ----------------------------------------------------------

    attach_function :audiocpp_request_create, [], :pointer
    attach_function :audiocpp_request_free, [:pointer], :void
    attach_function :audiocpp_request_set_text, [:pointer, :string, :string], :audiocpp_status
    attach_function :audiocpp_request_set_text_language, [:pointer, :string], :audiocpp_status
    attach_function :audiocpp_request_set_audio, [:pointer, :pointer, :size_t, :int, :int], :audiocpp_status
    attach_function :audiocpp_request_set_voice_audio, [:pointer, :pointer, :size_t, :int, :int], :audiocpp_status
    attach_function :audiocpp_request_set_voice_id, [:pointer, :string], :audiocpp_status
    attach_function :audiocpp_request_set_style_language, [:pointer, :string], :audiocpp_status
    attach_function :audiocpp_request_set_emotion, [:pointer, :string], :audiocpp_status
    attach_function :audiocpp_request_set_speaking_rate, [:pointer, :float], :audiocpp_status
    attach_function :audiocpp_request_set_pitch_shift, [:pointer, :float], :audiocpp_status
    attach_function :audiocpp_request_set_energy_scale, [:pointer, :float], :audiocpp_status
    attach_function :audiocpp_request_set_style_tag, [:pointer, :string, :string], :audiocpp_status

    ArtifactKind = enum(:audiocpp_artifact_kind, [
      :speaker_embedding, 0,
      :style_embedding, 1,
      :prompt_embedding, 2,
      :acoustic_tokens, 3,
      :midi, 4,
      :transcript_alignment, 5,
      :diarization_state, 6,
      :vad_state, 7,
      :custom, 8
    ])

    attach_function :audiocpp_request_add_artifact,
      [:pointer, :audiocpp_artifact_kind, :string, :pointer, :size_t, :pointer], :audiocpp_status
    attach_function :audiocpp_request_set_artifact_meta, [:pointer, :size_t, :string, :string], :audiocpp_status
    attach_function :audiocpp_request_set_option, [:pointer, :string, :string], :audiocpp_status
    attach_function :audiocpp_request_set_option_array, [:pointer, :string, :pointer, :size_t], :audiocpp_status

    # ---- Result -----------------------------------------------------------

    attach_function :audiocpp_result_free, [:pointer], :void
    attach_function :audiocpp_result_audio, [:pointer, :pointer, :pointer, :pointer, :pointer], :audiocpp_status
    attach_function :audiocpp_result_text, [:pointer, :pointer, :pointer], :audiocpp_status
    attach_function :audiocpp_result_custom_schema, [:pointer, :pointer, :pointer], :audiocpp_status
    attach_function :audiocpp_result_segment_count, [:pointer], :size_t
    attach_function :audiocpp_result_segment,
      [:pointer, :size_t, :pointer, :pointer, :pointer, :pointer], :audiocpp_status
    attach_function :audiocpp_result_speaker_turn_count, [:pointer], :size_t
    attach_function :audiocpp_result_speaker_turn,
      [:pointer, :size_t, :pointer, :pointer, :pointer, :pointer, :pointer], :audiocpp_status
    attach_function :audiocpp_result_word_count, [:pointer], :size_t
    attach_function :audiocpp_result_word,
      [:pointer, :size_t, :pointer, :pointer, :pointer, :pointer], :audiocpp_status
    attach_function :audiocpp_result_named_audio_count, [:pointer], :size_t
    attach_function :audiocpp_result_named_audio,
      [:pointer, :size_t, :pointer, :pointer, :pointer, :pointer, :pointer], :audiocpp_status
    attach_function :audiocpp_result_artifact_count, [:pointer], :size_t
    attach_function :audiocpp_result_artifact,
      [:pointer, :size_t, :pointer, :pointer, :pointer, :pointer], :audiocpp_status
    attach_function :audiocpp_result_artifact_meta_count, [:pointer, :size_t], :size_t
    attach_function :audiocpp_result_artifact_meta,
      [:pointer, :size_t, :size_t, :pointer, :pointer], :audiocpp_status

    # ---- Streaming --------------------------------------------------------

    StreamInputKind = enum(:audiocpp_stream_input_kind, [
      :none, 0,
      :audio_chunks, 1
    ])

    StreamOutputKind = enum(:audiocpp_stream_output_kind, [
      :final_result, 0,
      :pull_events, 1
    ])

    attach_function :audiocpp_stream_policy, [:pointer, :pointer, :pointer, :pointer, :pointer], :audiocpp_status
    attach_function :audiocpp_stream_start, [:pointer, :pointer], :audiocpp_status, blocking: true
    attach_function :audiocpp_stream_push,
      [:pointer, :pointer, :size_t, :int, :int, :int64, :pointer], :audiocpp_status, blocking: true
    attach_function :audiocpp_stream_next_event, [:pointer, :pointer], :audiocpp_status, blocking: true
    attach_function :audiocpp_stream_finish, [:pointer, :pointer], :audiocpp_status, blocking: true
    attach_function :audiocpp_stream_reset, [:pointer], :audiocpp_status, blocking: true

    attach_function :audiocpp_event_free, [:pointer], :void
    attach_function :audiocpp_event_is_final, [:pointer], :int
    attach_function :audiocpp_event_as_result, [:pointer], :pointer

    VoiceActivityKind = enum(:audiocpp_voice_activity_kind, [
      :speech_start, 0,
      :speech_end, 1,
      :speech_segment, 2
    ])

    attach_function :audiocpp_event_voice_activity_count, [:pointer], :size_t
    attach_function :audiocpp_event_voice_activity,
      [:pointer, :size_t, :pointer, :pointer, :pointer], :audiocpp_status

    # ---- Helpers ----------------------------------------------------------

    # Raises the Error subclass for a non-OK status, with the thread-local
    # detail read immediately after the failing call.
    def self.check!(status, operation)
      return if status == :ok

      detail = utf8(audiocpp_last_error)
      raise AudioCpp.error_class_for(status).new(
        operation: operation,
        status: status,
        status_name: utf8(audiocpp_status_string(status)),
        detail: detail
      )
    end

    # Borrowed C strings come back as binary; the C API speaks UTF-8.
    def self.utf8(string)
      string&.dup&.force_encoding(Encoding::UTF_8)
    end

    # Reads a `const char *` written into an out parameter.
    def self.read_string(out)
      pointer = out.read_pointer
      pointer.null? ? nil : utf8(pointer.read_string)
    end
  end
end
