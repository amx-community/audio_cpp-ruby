# frozen_string_literal: true

require_relative "../test_helper"

class ErrorsTest < Minitest::Test
  def test_every_status_maps_to_its_class
    expected = {
      invalid_argument: AudioCpp::InvalidArgumentError,
      unsupported_family: AudioCpp::UnsupportedFamilyError,
      load_failed: AudioCpp::ModelLoadError,
      runtime: AudioCpp::EngineError,
      out_of_memory: AudioCpp::OutOfMemoryError,
      out_of_range: AudioCpp::OutOfRangeError,
      not_available: AudioCpp::NotAvailableError
    }
    expected.each do |status, klass|
      assert_equal klass, AudioCpp.error_class_for(status)
      assert_operator klass, :<, AudioCpp::Error
    end
  end

  def test_check_carries_status_and_last_error
    status = AudioCpp::Native.audiocpp_options_set(nil, "key", "value")
    assert_equal :invalid_argument, status
    error = assert_raises(AudioCpp::InvalidArgumentError) { AudioCpp::Native.check!(status, "audiocpp_options_set") }
    assert_equal :invalid_argument, error.status
    assert_equal "audiocpp_options_set", error.operation
    refute_empty error.status_name
    refute_empty error.detail
    assert_includes error.message, error.detail
  end

  def test_ok_status_does_not_raise
    assert_nil AudioCpp::Native.check!(:ok, "anything")
  end

  def test_loading_a_file_that_is_not_a_model
    Dir.mktmpdir do |dir|
      path = File.join(dir, "not-a-model.gguf")
      File.write(path, "definitely not a model")
      error = assert_raises(AudioCpp::Error) { AudioCpp::Model.load(path) }
      assert_includes [:load_failed, :unsupported_family, :invalid_argument], error.status
      refute_empty error.detail
      assert_match(/AUDIOCPP_MODELS=full/, error.message) if error.detail.include?("no registered model loader")
    end
  end

  def test_unknown_family_hint
    Dir.mktmpdir do |dir|
      path = File.join(dir, "model.gguf")
      File.write(path, "x")
      error = assert_raises(AudioCpp::UnsupportedFamilyError) { AudioCpp::Model.load(path, family: "no_such_family") }
      assert_match(/family no_such_family is not in this build/, error.message)
      assert_match(/AUDIOCPP_MODELS=full/, error.message)
    end
  end

  def test_missing_model_file
    assert_raises(ArgumentError) { AudioCpp::Model.load("/nonexistent/model.gguf") }
  end
end
