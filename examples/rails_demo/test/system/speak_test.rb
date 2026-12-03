require "application_system_test_case"

class SpeakTest < ApplicationSystemTestCase
  test "the page plays the synthesized phrase" do
    skip_unless_models(Speech::TTS)
    visit speak_path
    fill_in "text", with: "Добрый день! Проверка синтеза."
    click_button "Speak"
    assert_selector "audio[src^='blob:']", visible: :all, wait: 60
  end
end

class SpeakResponseTest < ApplicationSystemTestCase
  driven_by :rack_test

  test "the form answers with a WAV" do
    skip_unless_models(Speech::TTS)
    visit speak_path
    fill_in "text", with: "Добрый день! Проверка синтеза."
    click_button "Speak"
    assert_equal "audio/wav", page.response_headers["Content-Type"]
    assert page.body.b.start_with?("RIFF")
    assert_operator page.body.bytesize, :>, 24_000
  end

  test "too long text is refused" do
    visit speech_path(text: "а" * 301)
    assert_equal 413, page.status_code
  end
end
