@text-reader @domain
Feature: Large-book performance
  Conversion happens once at link time with progress, into a per-chapter cache that
  is rebuilt when it is missing or corrupt.

  @wip @TXT-210
  Scenario: Conversion progress at link time
    Given a large book is being linked
    When the conversion runs
    Then the card shows conversion progress
    And playback is not interrupted

  @wip @TXT-210
  Scenario: Cache rebuilt after corruption
    Given a linked book whose converted cache is missing or fails its integrity check
    When the Text tab opens
    Then the cache is rebuilt from the stored file
    And a progress indicator is shown
