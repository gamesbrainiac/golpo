@downloads @domain
Feature: Preparing a download, rules
  The download step asks again only while the user waits, and never after a restart.

  @wip @DBR-202
  Scenario: Rate limit without a retry time
    Given a download step for "LibriVox" with a fake clock
    And the first getDownload fails with "rate-limited" and no retryAfterSeconds
    When the download step runs
    Then the download step ends with "Download will retry" and the action "Download now"
    And getDownload is called once

  @wip @DBR-202
  Scenario: No waiting after a restart
    Given a download step for "LibriVox" with a fake clock
    And the download step is showing "Preparing download"
    When the app is closed and opened again
    Then no getDownload call is made for that title until the user taps "Download"
