@search-to-listen @tooling @e2e
Feature: From a search to listening through the app's own screens
  The journey of journey.feature in the real app
  (app/integration_test/search_download_play_test.dart): the real screens,
  plugin sandbox, download manager and library, a fake credit plugin with its
  store, and the fake range server's answers over HTTPS inside the test. No
  request leaves the machine.

  The first scenario runs it here on the host, through
  app/test/e2e/search_download_play_journey_test.dart, with a fake audio
  player. The other two are the same file on a device, where the sound is
  decoded and played at volume zero (docs/device-tests.md). A device is never
  used by an agent or by CI, so they are run by hand.

  Scenario: The journey runs on the host against the fake range server
    When the host runs the journey with a fake credit plugin and the fake range server
    Then the journey passes with the book found, confirmed, downloaded, played while downloading and in the library

  # ONLY=search-download-play make e2e-android
  @owner-run
  Scenario: The journey runs on the connected tablet
    When the owner runs the journey on the connected Android tablet
    Then the run prints its passing result line

  # ONLY=search-download-play make e2e-ios
  @owner-run
  Scenario: The journey runs on the iOS simulator
    When the journey runs on an iOS simulator
    Then the run prints its passing result line
