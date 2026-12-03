# frozen_string_literal: true

module AudioCpp
  # Base class for everything this gem raises.
  #
  # Errors that come from a failing C call carry the call's status and the
  # thread-local detail (`audiocpp_last_error`) read right after it.
  class Error < StandardError
    attr_reader :operation, :status, :status_name, :detail

    def initialize(message = nil, operation: nil, status: nil, status_name: nil, detail: nil)
      @operation = operation
      @status = status
      @status_name = status_name
      @detail = detail
      super(message || compose_message)
    end

    private

    def compose_message
      parts = [operation, status_name].compact.join(": ")
      (detail.nil? || detail.empty?) ? parts : "#{parts} (#{detail})"
    end
  end

  # The shared library could not be found or loaded.
  class LibraryError < Error; end

  # The library speaks another ABI than this gem.
  class AbiMismatchError < LibraryError; end

  # A method was called on a handle after #close.
  class ClosedError < Error; end

  class InvalidArgumentError < Error; end

  class UnsupportedFamilyError < Error; end

  class ModelLoadError < Error; end

  # A failure inside the engine while running a task.
  class EngineError < Error; end

  class OutOfMemoryError < Error; end

  class OutOfRangeError < Error; end

  # The result does not carry the requested output (no audio, no text, ...).
  class NotAvailableError < Error; end

  # The WAV file uses an encoding this gem does not read.
  class UnsupportedFormatError < Error; end

  STATUS_ERRORS = {
    invalid_argument: InvalidArgumentError,
    unsupported_family: UnsupportedFamilyError,
    load_failed: ModelLoadError,
    runtime: EngineError,
    out_of_memory: OutOfMemoryError,
    out_of_range: OutOfRangeError,
    not_available: NotAvailableError
  }.freeze
  private_constant :STATUS_ERRORS

  # Maps a non-OK status Symbol to its Error subclass.
  def self.error_class_for(status)
    STATUS_ERRORS.fetch(status, Error)
  end
end
