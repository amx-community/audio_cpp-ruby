# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../ext/audio_cpp/builder"

class BuilderTest < Minitest::Test
  # CMake's layout: libaudiocpp.so -> libaudiocpp.so.0 -> libaudiocpp.so.0.1.0
  # (dylib: libaudiocpp.dylib -> libaudiocpp.0.dylib -> libaudiocpp.0.1.0.dylib).
  def test_installs_the_versioned_file_and_its_symlinks
    name = AudioCppBuild::Builder.library_name
    stem, ext = name.split(".", 2)
    real, soname = (ext == "dylib") ? ["#{stem}.0.1.0.dylib", "#{stem}.0.dylib"] : ["#{name}.0.1.0", "#{name}.0"]
    Dir.mktmpdir do |dir|
      bin = File.join(dir, "bin")
      install = File.join(dir, "native")
      FileUtils.mkdir_p([bin, install])
      File.write(File.join(bin, real), "library")
      File.symlink(real, File.join(bin, soname))
      File.symlink(soname, File.join(bin, name))
      File.write(File.join(install, name), "stale copy from an older layout")

      builder = AudioCppBuild::Builder.new(install_dir: install, work_dir: dir, out: StringIO.new)
      path = builder.send(:install_library_chain, File.join(bin, name))

      assert_equal File.join(install, name), path
      refute File.symlink?(File.join(install, real))
      assert_equal soname, File.readlink(File.join(install, name))
      assert_equal real, File.readlink(File.join(install, soname))
      assert_equal "library", File.read(path)
    end
  end

  # A ref that moved past the pin is refused, and the message says how to build it anyway.
  def test_a_ref_off_the_pin_is_refused_with_a_hint
    Dir.mktmpdir do |dir|
      repo = File.join(dir, "upstream")
      git = ->(*args) { system("git", "-C", repo, *args, out: File::NULL, err: File::NULL) || flunk("git #{args.join(" ")}") }
      FileUtils.mkdir_p(repo)
      git.call("init", "--quiet", "--initial-branch=main")
      File.write(File.join(repo, "README"), "x")
      git.call("add", "README")
      git.call("-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "--quiet", "-m", "x")
      actual = `git -C #{repo.shellescape} rev-parse HEAD`.strip

      builder = AudioCppBuild::Builder.new(install_dir: File.join(dir, "native"), work_dir: File.join(dir, "work"),
        env: {"AUDIOCPP_GIT_URL" => repo, "AUDIOCPP_GIT_REF" => "main"}, out: StringIO.new)
      error = assert_raises(AudioCppBuild::BuildError) { builder.send(:fetch) }
      assert_includes error.message, "expected #{AudioCppBuild::COMMIT}"
      assert_includes error.message, "also set AUDIOCPP_COMMIT=#{actual}"

      builder = AudioCppBuild::Builder.new(install_dir: File.join(dir, "native"), work_dir: File.join(dir, "work"),
        env: {"AUDIOCPP_GIT_URL" => repo, "AUDIOCPP_GIT_REF" => "main", "AUDIOCPP_COMMIT" => "0" * 40}, out: StringIO.new)
      error = assert_raises(AudioCppBuild::BuildError) { builder.send(:fetch) }
      assert_includes error.message, "check that AUDIOCPP_GIT_REF and AUDIOCPP_COMMIT name the same commit"
    end
  end
end
