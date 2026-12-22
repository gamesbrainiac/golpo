@chapter-matching @domain
Feature: Matching is local, fast and testable
  Matching runs offline, quickly and off the UI isolate.

  @wip @TXT-305
  Scenario: Offline matching
    Given airplane mode
    When a text is linked from the device
    Then matching completes and the summary is shown

  @wip @TXT-305
  Scenario: Large book
    When 500 audio chapters are matched against 500 text chapters
    Then matching completes within 1 second in the performance test
