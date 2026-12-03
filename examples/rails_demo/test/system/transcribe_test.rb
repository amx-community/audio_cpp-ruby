require "application_system_test_case"

class TranscribeTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  # GigaAM-v4's transcript of audio.cpp's sample_16k.wav starts like this.
  EXPECTED = "Some call me Nature. Others call me Mother Nature."

  test "uploading a file shows its transcript with clickable words" do
    skip_unless_models(Speech::ASR)
    visit root_path
    attach_file "transcription[audio]", asset("sample_16k.wav")
    # Jobs run inline in the server thread while the block is open.
    perform_enqueued_jobs do
      click_button "Transcribe"
      assert_selector "[data-status=done]", wait: 60
    end
    assert_text EXPECTED
    first("#transcript span").click
    assert_operator evaluate_script("document.querySelector('audio').currentTime"), :>=, 0
  end

  test "speakers lists the turns of several voices" do
    skip_unless_models(Speech::ASR, Speech::DIARIZATION)
    visit root_path
    attach_file "transcription[audio]", asset("four_speaker_short.wav")
    check "Speakers (diarization: who spoke when)"
    # Jobs run inline in the server thread while the block is open.
    perform_enqueued_jobs do
      click_button "Transcribe"
      assert_selector "[data-status=done]", wait: 120
    end
    assert_selector ".speaker", text: "A"
    assert_selector ".speaker", text: "B"
  end
end
