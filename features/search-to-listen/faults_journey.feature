@search-to-listen @tooling @e2e
Feature: A fault in the middle of a download
  The journey of app/integration_test/download_faults_test.dart in the real app:
  a book is bought for a credit through the screens, one of its files is
  complete and the next is half way, and then one thing breaks. The faults are
  put in at the edges: the HTTPS server inside the test, the device's connection
  and free space, and the disk under the part files. No request leaves the
  machine.

  It runs here on the host, through
  app/test/e2e/download_faults_journey_test.dart. On a device it is
  ONLY=download-faults make e2e-android (docs/device-tests.md), run by hand.

  Scenario: The process is killed in the middle of the journey
    When the process dies while the title downloads and the app launches again
    Then the download goes on from its part file and the library ends with one book for the title

  Scenario: The link expires in the middle of the journey
    When a link of the title expires while it downloads
    Then the descriptor is refreshed, the download goes on and the library ends with one book for the title

  Scenario: Wi-Fi is lost in the middle of the journey
    When Wi-Fi is lost while the title downloads and comes back
    Then the entry waits and then goes on by itself and the library ends with one book for the title

  Scenario: The disk is full in the middle of the journey
    When the device runs out of space while the title downloads
    Then the entry waits for storage, nothing is added to the library until it finishes and no credit is spent again

  Scenario: Sign-in expires in the middle of the journey
    When the plugin's sign-in has expired when a link must be refreshed
    Then the entry shows the sign-in fix and goes on after sign-in, with no second spend and one library book for the title
