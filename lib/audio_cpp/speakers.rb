# frozen_string_literal: true

module AudioCpp
  # Joins a transcript with a diarization of the same audio: every word goes to
  # the speaker whose turn overlaps it most (or the nearest turn within
  # `max_gap` seconds), and consecutive words of one speaker form an Utterance.
  #
  #   words = asr.transcribe(audio, timestamps: true).words
  #   turns = diar.diarize(audio).speaker_turns
  #   AudioCpp::Speakers.assign(words, turns).each { |u| puts "#{u.speaker}: #{u.text}" }
  module Speakers
    Utterance = Struct.new(:speaker, :words, keyword_init: true) do
      def text
        words.map(&:text).join(" ")
      end

      def start_seconds
        words.first.start_seconds
      end

      def end_seconds
        words.last.end_seconds
      end
    end

    module_function

    # Returns Utterances in word order; words no turn explains get speaker nil.
    def assign(words, turns, max_gap: 1.0)
      utterances = []
      words.each do |word|
        speaker = speaker_for(word, turns, max_gap)
        if !utterances.empty? && utterances.last.speaker == speaker
          utterances.last.words << word
        else
          utterances << Utterance.new(speaker: speaker, words: [word])
        end
      end
      utterances
    end

    def speaker_for(word, turns, max_gap)
      best = turns.max_by { |turn| overlap(word, turn) }
      return best.speaker if best && overlap(word, best).positive?

      nearest = turns.min_by { |turn| gap(word, turn) }
      nearest.speaker if nearest && gap(word, nearest) <= max_gap
    end

    def overlap(word, turn)
      [word.end_seconds, turn.end_seconds].min - [word.start_seconds, turn.start_seconds].max
    end

    def gap(word, turn)
      [turn.start_seconds - word.end_seconds, word.start_seconds - turn.end_seconds, 0].max
    end

    private_class_method :speaker_for, :overlap, :gap
  end
end
