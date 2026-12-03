require "audio_cpp"

# Decodes the upload with ffmpeg, transcribes it (and diarizes it when asked),
# stores the text, the words and the speaker turns, and pushes the result to
# the page through Turbo Streams.
class TranscribeJob < ApplicationJob
  queue_as :default
  discard_on ActiveJob::DeserializationError

  def perform(transcription)
    transcription.update!(status: "processing")
    transcription.broadcast_result
    transcription.audio.open do |file|
      Dir.mktmpdir do |dir|
        audio = AudioCpp::Audio.read(Speech.to_wav(file.path, dir))
        transcribe(transcription, audio)
      end
    end
  rescue Speech::Error, AudioCpp::Error => e
    transcription.update!(status: "failed", error: e.message)
  ensure
    transcription.broadcast_result
  end

  private

  def transcribe(transcription, audio)
    if audio.duration > Speech::MAX_SECONDS
      raise Speech::Error, "The file is #{audio.duration.round} s long; this demo stops at #{Speech::MAX_SECONDS} s"
    end

    result = Speech.asr.session(threads: Speech.threads) { |s| s.transcribe(audio, timestamps: true) }
    turns = transcription.speakers? ? speaker_turns(audio, result.words) : []
    transcription.update!(status: "done", duration: audio.duration, text: result.text, turns: turns,
      words: result.words.map { |w| { text: w.text, start: w.start_seconds.round(2), end: w.end_seconds.round(2) } })
  end

  # Turns of each voice, as A, B, ... in order of appearance, with their words.
  def speaker_turns(audio, words)
    turns = Speech.diarizer.session(task: :diar, threads: Speech.threads) { |s| s.diarize(audio).speaker_turns }
    letters = turns.map(&:speaker).uniq.each_with_index.to_h { |id, index| [ id, ("A".ord + index).chr ] }
    AudioCpp::Speakers.assign(words, turns).map do |utterance|
      { speaker: letters.fetch(utterance.speaker, "?"), start: utterance.start_seconds.round(2),
        end: utterance.end_seconds.round(2), text: utterance.text }
    end
  end
end
