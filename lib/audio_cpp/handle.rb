# frozen_string_literal: true

require "ffi"

module AudioCpp
  # Owns one C handle and frees it exactly once: on #close, or from a GC
  # finalizer if #close was never called. Freeing twice is a no-op.
  #
  # Internal: Model and Session wrap one of these.
  class Handle
    # `releaser` is called with the raw pointer, once. It must not refer to the
    # object that owns this handle, or the finalizer would keep it alive.
    def initialize(pointer, releaser)
      raise ArgumentError, "null handle" if pointer.nil? || pointer.null?

      @pointer = FFI::AutoPointer.new(pointer, releaser)
    end

    # The live pointer; raises ClosedError after #close.
    def pointer
      @pointer or raise ClosedError, "handle used after close"
    end

    def close
      pointer = @pointer
      @pointer = nil
      pointer&.free
      nil
    end

    def closed?
      @pointer.nil?
    end
  end
end
