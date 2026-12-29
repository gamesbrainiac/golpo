@companion-texts @tooling
Feature: Companion text journey
  The whole way through the app's own screens: find a text in the frozen
  Gutenberg catalogue, link it to an audiobook of 27 chapters, read along and
  move the audio from the text. The specs describe each step in its own
  scenario; these three join them and so carry the extra tag.

  The first scenario runs the journey on the host
  (app/integration_test/companion_text_journey_test.dart through
  app/test/e2e/companion_text_journey_test.dart): the real app, plugin,
  download, conversion, matching and reader, with a fake audio player and a
  server inside the test in place of the internet. The EPUB it serves has the
  novel's chapters and headings and made-up text. The other two are the same
  journey on real devices, where the sound is played too.

  @extra
  Scenario: Read along from search to listening
    When the listener searches the Search tab for "dracula" in the companion text journey
    Then the journey finds ebook 345 of Project Gutenberg marked "Free text" without a request
    And the journey offers the audiobook "Dracula" first of 2 audiobooks
    And the journey downloads the EPUB once and links it to the audiobook
    And the journey's book shows "27 of 27 audio chapters matched"
    And Read shows text chapter "CHAPTER I" in the journey while the audio is paused
    And the journey's text follows the audio into "CHAPTER II" while it plays
    And choosing "CHAPTER X" in the journey's contents leaves the audio before chapter 10
    And "Listen from this chapter" moves the journey's audio to chapter 10 and it keeps playing
    And the journey's text follows the audio again into "CHAPTER XI"

  # `ONLY=companion-text make e2e-android` (docs/device-tests.md)
  @extra @owner-run
  Scenario: The companion text journey on an Android device
    When the owner runs the companion text journey on an attached Android device
    Then the device journey passes with the sound played at volume zero

  # `make e2e-ios ONLY=companion-text`, on the developer's Mac: the full check
  # starts no simulator (docs/device-tests.md)
  @extra @owner-run
  Scenario: The companion text journey on the iOS simulator
    When the companion text journey runs on the iOS simulator
    Then the simulator journey passes
