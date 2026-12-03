# frozen_string_literal: true

require_relative "../test_helper"

class HandleTest < Minitest::Test
  # Counts releases without touching memory: the fake addresses are never dereferenced.
  class CountingReleaser
    attr_reader :released

    def initialize
      @released = Hash.new(0)
    end

    def call(pointer)
      @released[pointer.address] += 1
    end
  end

  def test_close_frees_once
    releaser = CountingReleaser.new
    handle = AudioCpp::Handle.new(FFI::Pointer.new(0x1000), releaser)
    handle.close
    handle.close
    assert_equal({0x1000 => 1}, releaser.released)
    assert_predicate handle, :closed?
  end

  def test_use_after_close_raises
    handle = AudioCpp::Handle.new(FFI::Pointer.new(0x2000), CountingReleaser.new)
    handle.close
    assert_raises(AudioCpp::ClosedError) { handle.pointer }
  end

  def test_null_pointer_is_refused
    assert_raises(ArgumentError) { AudioCpp::Handle.new(FFI::Pointer::NULL, CountingReleaser.new) }
  end

  def test_finalizer_and_close_never_free_twice
    releaser = CountingReleaser.new
    100.times do |i|
      handle = AudioCpp::Handle.new(FFI::Pointer.new(0x10_000 + (i * 16)), releaser)
      handle.close if i.even?
    end
    GC.start(full_mark: true, immediate_sweep: true)
    assert(releaser.released.values.all? { |count| count == 1 }, "a handle was released more than once")
    assert_equal 50, (0...100).step(2).count { |i| releaser.released.key?(0x10_000 + (i * 16)) }
  end

  # Real C handles under GC.stress: explicit closes, finalizers and a double
  # close must not double free (glibc and the macOS allocator abort on that).
  def test_real_handles_under_gc_stress
    GC.stress = true
    begin
      40.times do |i|
        options = AudioCpp::Handle.new(AudioCpp::Native.audiocpp_options_create,
          AudioCpp::Native.method(:audiocpp_options_free))
        request = AudioCpp::Handle.new(AudioCpp::Native.audiocpp_request_create,
          AudioCpp::Native.method(:audiocpp_request_free))
        AudioCpp::Native.audiocpp_options_set(options.pointer, "key", "value #{i}")
        next unless i.even?

        options.close
        request.close
        request.close
      end
    ensure
      GC.stress = false
    end
    GC.start(full_mark: true, immediate_sweep: true)
    pass
  end
end
