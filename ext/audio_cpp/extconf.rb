# frozen_string_literal: true

# Builds libaudiocpp (audio.cpp's C API) from source and installs it into the
# gem's lib/audio_cpp/native directory. There is no Ruby C extension: the gem
# loads the library with FFI, so the Makefile written at the end does nothing.
#
# Set AUDIOCPP_LIB to an existing libaudiocpp to skip the build entirely.
# See builder.rb for the other knobs (AUDIOCPP_MODELS, AUDIOCPP_JOBS, ...).

require_relative "builder"

def write_noop_makefile
  File.write("Makefile", <<~MAKE)
    all:
    \t@:
    install:
    \t@:
    clean:
    \t@:
    distclean:
    \t@:
    .PHONY: all install clean distclean
  MAKE
end

gem_lib = File.expand_path("../../lib/audio_cpp/native", __dir__)

if ENV["AUDIOCPP_LIB"] && !ENV["AUDIOCPP_LIB"].strip.empty?
  puts "[audio_cpp] AUDIOCPP_LIB is set (#{ENV["AUDIOCPP_LIB"]}); not building libaudiocpp"
else
  begin
    AudioCppBuild::Builder.new(install_dir: gem_lib, work_dir: File.expand_path("tmp", __dir__)).run
  rescue AudioCppBuild::BuildError => e
    abort "[audio_cpp] #{e.message}"
  end
end

write_noop_makefile
