@downloads @domain
Feature: Preparing a download, rules
  The download step asks again while the source prepares, and resumes after a restart (design D15).

  Scenario: Rate limit without a retry time
    Given a download step for "LibriVox" with a fake clock
    And the first getDownload fails with "rate-limited" and no retryAfterSeconds
    When the download step runs
    Then the download step ends with "Download will retry" and the action "Download now"
    And getDownload is called once

  @wip @DBR-704
  Scenario: Preparing resumes after a restart
    Given a download step for "LibriVox" with a fake clock
    And the download step is showing "Preparing download"
    When the app is closed and opened again
    Then the entry of that title is shown as preparing
    And one getDownload call is made for that title at once, without a tap
