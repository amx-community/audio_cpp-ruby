# frozen_string_literal: true

module AudioCpp
  VERSION = "0.1.0"

  # The C ABI these bindings were written against (include/audiocpp.h).
  # A library with another major, or an older minor, is refused at load time.
  ABI_MAJOR = 0
  ABI_MINOR = 4
end
