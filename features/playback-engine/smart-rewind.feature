@playback-engine @domain
Feature: Smart rewind
  Resuming after a pause rewinds by an amount that grows with the length of the
  pause: 0 s under 10 s, 5 s under 1 minute, 10 s under 10 minutes, 15 s under
  1 hour and 30 s beyond. It can be turned off.

  @wip @PLY-108
  Scenario: Short pause no rewind
    Given playback was paused for 5 seconds at "10:00"
    When the user resumes
    Then playback continues from "10:00"

  @wip @PLY-108
  Scenario: Long pause rewinds more
    Given playback was paused for 2 hours at "10:00"
    When the user resumes
    Then playback restarts at "9:30"

  @wip @PLY-108
  Scenario: Smart rewind disabled
    Given smart rewind is turned off
    When the user resumes after a 2 hour pause
    Then playback continues at the paused position

  @wip @PLY-108
  Scenario: Rewind never goes before zero
    Given a pause of 2 hours at position "0:10"
    When the user resumes
    Then playback starts at "0:00"
