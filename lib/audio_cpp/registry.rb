# frozen_string_literal: true

require "ffi"

module AudioCpp
  # Short-lived `audiocpp_registry`. A loaded model keeps its registry alive
  # internally, so the Ruby side frees it right after loading. Internal.
  module Registry
    module_function

    def open
      out = FFI::MemoryPointer.new(:pointer)
      Native.check!(Native.audiocpp_registry_create(nil, out), "audiocpp_registry_create")
      registry = out.read_pointer
      begin
        yield registry
      ensure
        Native.audiocpp_registry_free(registry)
      end
    end

    def families
      open do |registry|
        out = FFI::MemoryPointer.new(:pointer)
        Array.new(Native.audiocpp_registry_family_count(registry)) do |index|
          Native.check!(Native.audiocpp_registry_family(registry, index, out), "audiocpp_registry_family")
          Native.read_string(out)
        end
      end
    end
  end

  # Short-lived `audiocpp_options` built from a Hash; yields NULL for an empty
  # Hash. Internal.
  module Options
    module_function

    def open(options)
      return yield FFI::Pointer::NULL if options.nil? || options.empty?

      pointer = Native.audiocpp_options_create
      raise OutOfMemoryError, "audiocpp_options_create returned NULL" if pointer.null?

      begin
        options.each do |key, value|
          Native.check!(Native.audiocpp_options_set(pointer, key.to_s, value.to_s), "audiocpp_options_set #{key}")
        end
        yield pointer
      ensure
        Native.audiocpp_options_free(pointer)
      end
    end
  end
  private_constant :Registry, :Options
end
