# The audio.cpp models of this process. Each one is loaded on first use and
# kept for the life of the process (Puma worker or Solid Queue worker); jobs
# and requests open a cheap Session on it. Sessions of one model run one at a
# time (the gem serialises them), so a single model per process is enough for
# a demo; load more for parallel inference.
module Speech
  class Error < StandardError; end

  class MissingModel < Error
    def initialize(id)
      super("Model #{id} is not downloaded. Run bin/rails audio_cpp:models:fetch")
    end
  end

  ASR = "gigaam-v4"
  DIARIZATION = "nemotron-3-diarization"
  TTS = "gigaedge-tts"
  MODEL_IDS = [ASR, DIARIZATION, TTS].freeze

  # Longest upload transcribed; longer files fail fast instead of tying up the worker.
  MAX_SECONDS = 10 * 60

  LOCK = Mutex.new

  module_function

  def models_dir
    ENV.fetch("AUDIO_CPP_MODELS_DIR") { Rails.root.join("storage/models").to_s }
  end

  # Where the models live, without leaking absolute paths into the page.
  def models_dir_label
    ENV["AUDIO_CPP_MODELS_DIR"].present? ? "$AUDIO_CPP_MODELS_DIR" : "storage/models"
  end

  def available?(id)
    require "audio_cpp/models"
    AudioCpp::Models.installed?(id, dir: models_dir)
  end

  # Engine threads per inference call.
  def threads
    Integer(ENV.fetch("AUDIO_CPP_THREADS") { Etc.nprocessors })
  end

  def asr = model(ASR)
  def diarizer = model(DIARIZATION)
  def tts = model(TTS)

  def model(id)
    LOCK.synchronize do
      @models ||= {}
      @models[id] ||= begin
        raise MissingModel, id unless available?(id)

        load_library
        AudioCpp::Model.load(AudioCpp::Models.path(id, dir: models_dir))
      end
    end
  end

  def load_library
    require "audio_cpp"
    AudioCpp.on_log(level: :warn) { |_level, message| Rails.logger.warn("[audio.cpp] #{message.chomp}") }
  end

  # Decodes any audio or video file to 16 kHz mono 16-bit WAV with ffmpeg.
  def to_wav(input, dir)
    output = File.join(dir, "input.wav")
    command = [ "ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-i", input.to_s,
      "-vn", "-ac", "1", "-ar", "16000", "-c:a", "pcm_s16le", output ]
    _out, err, status = Open3.capture3(*command)
    raise Error, "ffmpeg could not decode the file: #{err.strip}" unless status.success?

    output
  rescue Errno::ENOENT
    raise Error, "ffmpeg is not installed (apt install ffmpeg / brew install ffmpeg)"
  end
end
