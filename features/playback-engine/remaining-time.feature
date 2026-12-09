@playback-engine @domain
Feature: Remaining time
  Time remaining in the chapter and in the book is divided by the current
  playback speed and follows changes of speed and position.

  @wip @PLY-107
  Scenario: Remaining time adjusted for speed
    Given "60:00" remain in the book
    And the speed is "2.0"
    When the remaining time is shown
    Then the remaining time reads "30:00"

  @wip @PLY-107
  Scenario: Speed change updates remaining time
    Given "30:00" remain in the chapter
    And the speed is "1.0"
    When the user sets speed to "1.5"
    Then the remaining chapter time reads "20:00"
