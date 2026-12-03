# frozen_string_literal: true

require_relative "../test_helper"

class NativeTest < Minitest::Test
  # Every entry point of include/audiocpp.h at ABI 0.4. ABI 0.5 added
  # audiocpp_stream_set_event_callback, which is deliberately not bound.
  ENTRY_POINTS = %i[
    audiocpp_abi_version audiocpp_build_version audiocpp_event_as_result audiocpp_event_free
    audiocpp_event_is_final audiocpp_event_voice_activity audiocpp_event_voice_activity_count audiocpp_last_error
    audiocpp_log_set audiocpp_model_description audiocpp_model_family audiocpp_model_free audiocpp_model_language
    audiocpp_model_language_count audiocpp_model_load audiocpp_model_option audiocpp_model_option_count
    audiocpp_model_supports audiocpp_model_supports_speaker_reference audiocpp_model_supports_style_condition
    audiocpp_model_supports_timestamps audiocpp_options_create audiocpp_options_free audiocpp_options_set
    audiocpp_registry_create audiocpp_registry_family audiocpp_registry_family_count audiocpp_registry_free
    audiocpp_request_add_artifact audiocpp_request_create audiocpp_request_free audiocpp_request_set_artifact_meta
    audiocpp_request_set_audio audiocpp_request_set_emotion audiocpp_request_set_energy_scale
    audiocpp_request_set_option audiocpp_request_set_option_array audiocpp_request_set_pitch_shift
    audiocpp_request_set_speaking_rate audiocpp_request_set_style_language audiocpp_request_set_style_tag
    audiocpp_request_set_text audiocpp_request_set_text_language audiocpp_request_set_voice_audio
    audiocpp_request_set_voice_id audiocpp_result_artifact audiocpp_result_artifact_count
    audiocpp_result_artifact_meta audiocpp_result_artifact_meta_count audiocpp_result_audio
    audiocpp_result_custom_schema audiocpp_result_free audiocpp_result_named_audio
    audiocpp_result_named_audio_count audiocpp_result_segment audiocpp_result_segment_count
    audiocpp_result_speaker_turn audiocpp_result_speaker_turn_count audiocpp_result_text audiocpp_result_word
    audiocpp_result_word_count audiocpp_session_create audiocpp_session_create_with_impl audiocpp_session_family
    audiocpp_session_free audiocpp_session_prepare audiocpp_session_run audiocpp_status_string
    audiocpp_stream_finish audiocpp_stream_next_event audiocpp_stream_policy audiocpp_stream_push
    audiocpp_stream_reset audiocpp_stream_start audiocpp_task_count audiocpp_task_from_spec_name
    audiocpp_task_name
  ].freeze

  def test_library_loads
    assert File.exist?(AudioCpp.library_path) || AudioCpp.library_path == "audiocpp"
    refute_empty AudioCpp.version
  end

  def test_every_entry_point_is_attached
    assert_equal 77, ENTRY_POINTS.size
    ENTRY_POINTS.each { |name| assert AudioCpp::Native.respond_to?(name), "#{name} is not attached" }
  end

  def test_abi_version_matches_the_gem
    major, minor, = AudioCpp.abi_version.split(".").map(&:to_i)
    assert_equal AudioCpp::ABI_MAJOR, major
    assert_operator minor, :>=, AudioCpp::ABI_MIN_MINOR
  end

  def test_abi_check_refuses_another_major
    error = assert_raises(AudioCpp::AbiMismatchError) { AudioCpp::Native.check_abi!(1 << 16) }
    assert_match(/C ABI 1\.0\.0/, error.message)
    assert_kind_of AudioCpp::LibraryError, error
  end

  def test_abi_check_refuses_an_older_minor
    assert_raises(AudioCpp::AbiMismatchError) { AudioCpp::Native.check_abi!(0x000300) }
  end

  def test_abi_check_accepts_0_4_0_5_and_newer_minors
    assert_equal 0x000500, AudioCpp::Native.check_abi!(0x000500)
    assert_equal 0x000401, AudioCpp::Native.check_abi!(0x000401)
    assert_equal 0x000907, AudioCpp::Native.check_abi!(0x000907)
  end

  def test_families_are_strings
    families = AudioCpp.families
    refute_empty families
    assert(families.all? { |family| family.is_a?(String) && !family.empty? })
    assert_equal families.uniq, families
  end

  def test_task_vocabulary
    assert_includes AudioCpp.tasks, "asr"
    assert_includes AudioCpp.tasks, "tts"
    assert_includes AudioCpp.tasks, "diar"
    assert_equal "gen", AudioCpp.task_from_spec_name("music")
    assert_nil AudioCpp.task_from_spec_name("no-such-task")
  end

  def test_status_strings
    assert_equal :ok, AudioCpp::Native::Status[0]
    refute_empty AudioCpp::Native.audiocpp_status_string(:not_available)
  end
end
