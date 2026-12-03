ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

module ActiveSupport
  class TestCase
    # Inference is CPU-bound and loads big models: one process is plenty.
    parallelize(workers: 1)

    # The demo's tests need the GGUFs; without them they skip and say so.
    def skip_unless_models(*ids)
      missing = ids.reject { |id| Speech.available?(id) }
      return if missing.empty?

      skip "models missing in #{Speech.models_dir}: #{missing.join(", ")} " \
        "(run bin/rails audio_cpp:models:fetch, or set AUDIO_CPP_MODELS_DIR)"
    end

    # audio.cpp's test clips (assets/resources in the audio.cpp tree).
    def asset(name)
      dir = ENV["AUDIO_CPP_TEST_ASSETS"]
      skip "set AUDIO_CPP_TEST_ASSETS to audio.cpp's assets/resources to run this test" if dir.blank?
      File.join(dir, name)
    end
  end
end
