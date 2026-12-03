# frozen_string_literal: true

module AudioCpp
  VERSION = "0.2.0"

  # The C ABI these bindings were written against (include/audiocpp.h).
  ABI_MAJOR = 0
  ABI_MINOR = 5
  # The oldest minor they accept: 0.5 only added audiocpp_stream_set_event_callback,
  # which these bindings do not use. Another major, or an older minor, is
  # refused at load time.
  ABI_MIN_MINOR = 4
end
