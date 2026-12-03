# frozen_string_literal: true

require "bundler/gem_tasks"
require "minitest/test_task"
require "standard/rake"

Minitest::TestTask.create(:test) do |t|
  t.test_globs = ["test/unit/**/*_test.rb"]
end

namespace :test do
  desc "Run the integration tests (set AUDIO_CPP_TEST_GIGAAM, AUDIO_CPP_TEST_TTS, AUDIO_CPP_TEST_DIAR)"
  Minitest::TestTask.create(:integration) do |t|
    t.test_globs = ["test/integration/**/*_test.rb"]
  end

  desc "Run unit and integration tests"
  task all: [:test, :integration]
end

desc "Build libaudiocpp into lib/audio_cpp/native (same knobs as gem install)"
task :compile do
  require_relative "ext/audio_cpp/builder"
  install_dir = File.expand_path("lib/audio_cpp/native", __dir__)
  AudioCppBuild::Builder.new(install_dir: install_dir, work_dir: File.expand_path("tmp/build", __dir__)).run
end

task default: [:test, :standard]
