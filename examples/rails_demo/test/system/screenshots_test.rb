require "application_system_test_case"

# SCREENSHOTS=1 bin/rails test test/system/screenshots_test.rb refreshes the
# pictures in docs/ used by the README.
class ScreenshotsTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  setup { skip "set SCREENSHOTS=1 to refresh docs/*.png" unless ENV["SCREENSHOTS"] }

  test "pages" do
    skip_unless_models(*Speech::MODEL_IDS)
    visit root_path
    attach_file "transcription[audio]", asset("four_speaker_short.wav")
    check "Speakers (diarization: who spoke when)"
    # Jobs run inline in the server thread while the block is open.
    perform_enqueued_jobs do
      click_button "Transcribe"
      assert_selector "[data-status=done]", wait: 120
    end
    page.save_screenshot(Rails.root.join("docs/transcribe.png"))

    visit speak_path
    click_button "Speak"
    assert_selector "audio[src^='blob:']", visible: :all, wait: 60
    page.save_screenshot(Rails.root.join("docs/speak.png"))

    visit models_path
    page.save_screenshot(Rails.root.join("docs/models.png"))
  end
end
