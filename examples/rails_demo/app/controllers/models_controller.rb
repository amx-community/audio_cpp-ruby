class ModelsController < ApplicationController
  def index
    require "audio_cpp/models"
    @models = AudioCpp::Models.catalog.select { |spec| Speech::MODEL_IDS.include?(spec.id) }
    @library = library_info
  end

  private

  def library_info
    require "audio_cpp"
    source = ENV["AUDIOCPP_LIB"].present? ? "from AUDIOCPP_LIB" : "built into the audio_cpp gem"
    { source: source, version: AudioCpp.version, abi: AudioCpp.abi_version, families: AudioCpp.families.size }
  rescue AudioCpp::LibraryError, LoadError => e
    { error: e.message }
  end
end
