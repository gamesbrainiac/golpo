@playback-engine @domain
Feature: Play while downloading
  A downloading book can be played once its first file is complete. Only
  completed files play, and playback waits when it reaches a file that is not
  yet complete.

  @wip @PLY-112
  Scenario: Start after first file completes
    Given a downloading book whose first file is complete
    When the user taps play
    Then playback starts

  @wip @PLY-112
  Scenario: Play before first file completes
    Given a downloading book with no complete file
    When the user taps play
    Then play is unavailable
    And the book shows that it is downloading

  @wip @PLY-112
  Scenario: Catch up with the download
    Given playback reaches the end of the last complete file while the download continues
    When the next file is still incomplete
    Then the player shows a waiting state
    And playback resumes automatically when the file completes

  @wip @PLY-112
  Scenario: Offline while waiting
    Given the player is waiting for a file
    And the device is offline
    When 30 seconds pass without progress
    Then the player shows that the download is stalled
    And the player offers to keep waiting or stop
