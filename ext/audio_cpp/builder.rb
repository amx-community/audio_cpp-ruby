# frozen_string_literal: true

require "etc"
require "fileutils"
require "open3"
require "rbconfig"
require "shellwords"

module AudioCppBuild
  # The audio.cpp commit this gem version is built and tested against:
  # upstream main (no release tag carries the families this gem tests), fetched
  # by its SHA. Intel AMX users can build the amx-community fork instead, see
  # the README.
  GIT_URL = "https://github.com/0xShug0/audio.cpp.git"
  COMMIT = "c3ff640dba79c584936e1ce6aa058770ff8fc0c9"

  class BuildError < StandardError; end

  # Built when AUDIOCPP_MODELS is not set: popular speech families, a few
  # minutes to build. Silero and MarbleNet VAD are always built in.
  DEFAULT_MODELS = %w[
    gigaam_asr crisperwhisper parakeet_tdt nemotron_3_diar kokoro_tts gigaedge_tts cosyvoice3
  ].freeze

  # Fetches audio.cpp at a verified commit and builds libaudiocpp with CMake.
  #
  # Environment:
  #   AUDIOCPP_MODELS       unset: DEFAULT_MODELS; "full": every family; "core":
  #                         only the built-in VADs; or a comma-separated list of
  #                         model targets, e.g. "gigaam_asr,nemotron_3_diar"
  #   AUDIOCPP_SOURCE_DIR   build this existing checkout instead of fetching
  #   AUDIOCPP_GIT_URL      fetch from another remote or a local mirror
  #   AUDIOCPP_GIT_REF      tag or branch to fetch (default: AUDIOCPP_COMMIT itself)
  #   AUDIOCPP_COMMIT       full SHA the fetched ref must resolve to (default:
  #                         the pinned COMMIT)
  #   AUDIOCPP_BUILD_DIR    keep sources and the build tree here (reused by
  #                         later builds); by default a temporary tree is
  #                         deleted once the library is installed
  #   AUDIOCPP_JOBS         parallel build jobs (default: processor count)
  #   AUDIOCPP_NATIVE       "0" builds portable CPU kernels instead of -march=native
  #   AUDIOCPP_CMAKE_ARGS   extra CMake arguments, e.g. "-DENGINE_ENABLE_VULKAN=ON"
  class Builder
    def initialize(install_dir:, work_dir:, env: ENV, out: $stdout)
      @install_dir = install_dir
      @env = env
      @out = out
      @keep = !blank?(env["AUDIOCPP_BUILD_DIR"])
      @work_dir = @keep ? File.expand_path(env["AUDIOCPP_BUILD_DIR"]) : work_dir
    end

    def run
      check_tools
      source = source_dir
      build = File.join(@work_dir, "build")
      configure(source, build)
      compile(build)
      install(source, build)
      FileUtils.rm_rf(@work_dir) unless @keep
      @install_dir
    end

    # The library file name CMake produces and the gem loads.
    def self.library_name
      RbConfig::CONFIG["host_os"].match?(/darwin/) ? "libaudiocpp.dylib" : "libaudiocpp.so"
    end

    private

    def check_tools
      missing = []
      missing << "cmake (3.21 or newer)" unless which("cmake")
      missing << "git" unless which("git") || !blank?(@env["AUDIOCPP_SOURCE_DIR"])
      missing << "a C++17 compiler (g++ or clang++)" unless compiler
      return if missing.empty?

      raise BuildError, <<~MSG
        audio_cpp needs #{missing.join(", ")} to build libaudiocpp from source.
        Install them (Debian/Ubuntu: apt install cmake g++ git; macOS: xcode-select --install && brew install cmake),
        or point AUDIOCPP_LIB at a libaudiocpp you built yourself and reinstall.
      MSG
    end

    def compiler
      candidates = [@env["CXX"], "c++", "g++", "clang++"].reject { |name| blank?(name) }
      candidates.find { |name| which(name.split.first) }
    end

    def source_dir
      local = @env["AUDIOCPP_SOURCE_DIR"]
      return File.expand_path(local) unless blank?(local)

      fetch
    end

    def fetch
      url = @env.fetch("AUDIOCPP_GIT_URL", GIT_URL)
      commit = @env.fetch("AUDIOCPP_COMMIT", COMMIT)
      # Without a ref the commit is fetched by its SHA (GitHub serves any reachable one).
      ref = @env["AUDIOCPP_GIT_REF"].to_s.strip
      ref = commit if ref.empty?
      raise BuildError, "AUDIOCPP_COMMIT must be a full 40-character SHA, got #{commit.inspect}" unless commit.match?(/\A\h{40}\z/)

      source = File.join(@work_dir, "audio.cpp")
      if File.directory?(File.join(source, ".git")) && head(source) == commit
        log "audio.cpp #{commit[0, 12]} already in #{source}"
        return source
      end

      log "fetching audio.cpp #{ref} from #{url}"
      FileUtils.rm_rf(source)
      FileUtils.mkdir_p(source)
      sh "git", "init", "--quiet", source
      sh "git", "-C", source, "fetch", "--quiet", "--depth", "1", url, ref
      sh "git", "-C", source, "-c", "advice.detachedHead=false", "checkout", "--quiet", "FETCH_HEAD"
      actual = head(source)
      unless actual == commit
        hint = if @env.key?("AUDIOCPP_COMMIT")
          "check that AUDIOCPP_GIT_REF and AUDIOCPP_COMMIT name the same commit"
        else
          "this gem version is tested with #{commit}; to build #{actual} anyway, also set AUDIOCPP_COMMIT=#{actual}"
        end
        raise BuildError, "audio.cpp #{ref} from #{url} is #{actual}, expected #{commit}; refusing to build it (#{hint})"
      end

      log "audio.cpp verified at #{commit}"
      source
    end

    def head(source)
      stdout, status = Open3.capture2("git", "-C", source, "rev-parse", "HEAD")
      status.success? ? stdout.strip : nil
    end

    def configure(source, build)
      args = ["cmake", "-S", source, "-B", build, *generator, *cmake_flags]
      args.concat(Shellwords.split(@env["AUDIOCPP_CMAKE_ARGS"])) unless blank?(@env["AUDIOCPP_CMAKE_ARGS"])
      log "configuring: #{model_set_description}"
      sh(*args)
    end

    def generator
      which("ninja") ? ["-G", "Ninja"] : []
    end

    def cmake_flags
      flags = %w[
        -DCMAKE_BUILD_TYPE=Release
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5
        -DAUDIOCPP_BUILD_C_API=ON
        -DAUDIOCPP_DEPLOYMENT_BUILD=ON
        -DAUDIOCPP_BUILD_NATIVE_MODEL_MANAGER=OFF
        -DENGINE_BUILD_TESTS=OFF
        -DENGINE_BUILD_EXAMPLES=OFF
      ]
      flags << "-DENGINE_ENABLE_NATIVE_CPU=#{(@env["AUDIOCPP_NATIVE"] == "0") ? "OFF" : "ON"}"
      flags.concat(platform_flags)
      flags.concat(model_flags)
    end

    def platform_flags
      if macos?
        # AppleClang has no OpenMP; the Metal shaders are embedded so no `metal`
        # compiler (absent from the Command Line Tools) is needed.
        %w[-DENGINE_ENABLE_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DENGINE_ENABLE_OPENMP=OFF -DENGINE_ENABLE_ANE=OFF]
      else
        %w[-DENGINE_ENABLE_METAL=OFF]
      end
    end

    def models
      requested = @env["AUDIOCPP_MODELS"].to_s.strip
      requested.empty? ? DEFAULT_MODELS.join(",") : requested.delete(" ")
    end

    def model_flags
      case models
      when "full" then ["-DAUDIOCPP_MODEL_SET=full"]
      when "core" then ["-DAUDIOCPP_MODEL_SET=core"]
      else ["-DAUDIOCPP_MODEL_SET=custom", "-DAUDIOCPP_MODELS=#{models.tr(",", ";")}"]
      end
    end

    def model_set_description
      case models
      when "full" then "every model family"
      when DEFAULT_MODELS.join(",") then "the default families #{models} (AUDIOCPP_MODELS=full builds all)"
      else "models: #{models}"
      end
    end

    def compile(build)
      jobs = @env.fetch("AUDIOCPP_JOBS", Etc.nprocessors.to_s)
      log "building libaudiocpp with #{jobs} jobs (this takes a while)"
      sh "cmake", "--build", build, "--target", "audiocpp", "--parallel", jobs
    end

    def install(source, build)
      library = File.join(build, "bin", self.class.library_name)
      raise BuildError, "the build finished but #{library} is missing" unless File.exist?(library)

      FileUtils.mkdir_p(@install_dir)
      target = install_library_chain(library)
      vad = File.join(source, "assets", "framework", "models", "silero_vad")
      if File.directory?(vad)
        FileUtils.mkdir_p(File.join(@install_dir, "assets", "framework", "models"))
        FileUtils.cp_r(vad, File.join(@install_dir, "assets", "framework", "models"))
      end
      write_build_info(source)
      log "installed #{target}"
    end

    # Recreates CMake's layout: the real, versioned file and the symlinks that
    # lead to it (libaudiocpp.so -> .so.0 -> .so.0.1.0 on Linux,
    # libaudiocpp.dylib -> .0.dylib -> .0.1.0.dylib on macOS), so the SONAME /
    # install name inside the library names a file that exists.
    def install_library_chain(library)
      links = []
      current = library
      while File.symlink?(current)
        links << [File.basename(current), File.basename(File.readlink(current))]
        current = File.expand_path(File.readlink(current), File.dirname(current))
      end
      real = File.join(@install_dir, File.basename(current))
      ([File.basename(current)] + links.map(&:first)).each { |name| FileUtils.rm_f(File.join(@install_dir, name)) }
      FileUtils.cp(current, real)
      links.each { |name, target| File.symlink(target, File.join(@install_dir, name)) }
      File.join(@install_dir, self.class.library_name)
    end

    def write_build_info(source)
      info = {
        "commit" => head(source) || "unknown",
        "models" => models,
        "native" => @env["AUDIOCPP_NATIVE"] != "0",
        "cmake_args" => @env["AUDIOCPP_CMAKE_ARGS"].to_s
      }
      File.write(File.join(@install_dir, "BUILD_INFO"), info.map { |key, value| "#{key}=#{value}\n" }.join)
    end

    def sh(*command)
      log "$ #{command.shelljoin}"
      return if system(*command)

      raise BuildError, "command failed (#{$?.exitstatus}): #{command.shelljoin}"
    end

    def which(name)
      return nil if blank?(name)
      return name if File.executable?(name) && !File.directory?(name)

      ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { |dir| File.join(dir, name) }
        .find { |path| File.executable?(path) && !File.directory?(path) }
    end

    def macos?
      RbConfig::CONFIG["host_os"].match?(/darwin/)
    end

    def blank?(value)
      value.nil? || value.strip.empty?
    end

    def log(message)
      @out.puts("[audio_cpp] #{message}")
      @out.flush
    end
  end
end
