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
end
