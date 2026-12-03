# frozen_string_literal: true

require "rbconfig"

module AudioCpp
  # Finds libaudiocpp: ENV["AUDIOCPP_LIB"], then the copy built into the gem,
  # then the system loader's search path.
  module LibraryPath
    BUNDLED_DIR = File.expand_path("native", __dir__)

    module_function

    def file_name
      macos? ? "libaudiocpp.dylib" : "libaudiocpp.so"
    end

    def bundled
      File.join(BUNDLED_DIR, file_name)
    end

    # The path (or bare name) to hand to the dynamic loader.
    def resolve(env: ENV)
      explicit = env["AUDIOCPP_LIB"]
      if explicit && !explicit.empty?
        return explicit if File.file?(explicit)

        raise LibraryError, "AUDIOCPP_LIB points to #{explicit}, which is not a file"
      end
      return bundled if File.file?(bundled)

      "audiocpp"
    end

    def macos?
      RbConfig::CONFIG["host_os"].match?(/darwin/)
    end
  end
end
