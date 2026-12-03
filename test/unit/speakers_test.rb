# frozen_string_literal: true

require_relative "../test_helper"

class SpeakersTest < Minitest::Test
  def word(text, from, to)
    AudioCpp::Word.new(text: text, start_sample: from * 100, end_sample: to * 100, confidence: 1.0, sample_rate: 100)
  end

  def turn(speaker, from, to)
    AudioCpp::SpeakerTurn.new(speaker: speaker, start_sample: from * 100, end_sample: to * 100, confidence: 1.0,
      sample_rate: 100)
  end

  def test_words_follow_the_most_overlapping_turn
    words = [word("hello", 0.0, 0.5), word("there", 0.6, 1.0), word("hi", 1.2, 1.5), word("again", 1.9, 2.2)]
    turns = [turn("speaker_0", 0.0, 1.1), turn("speaker_1", 1.1, 2.0)]
    utterances = AudioCpp::Speakers.assign(words, turns)
    assert_equal %w[speaker_0 speaker_1], utterances.map(&:speaker)
    assert_equal ["hello there", "hi again"], utterances.map(&:text)
    assert_in_delta 1.2, utterances.last.start_seconds
  end

  def test_far_words_get_no_speaker
    utterances = AudioCpp::Speakers.assign([word("late", 9.0, 9.5)], [turn("speaker_0", 0.0, 1.0)])
    assert_nil utterances.first.speaker
  end
end
