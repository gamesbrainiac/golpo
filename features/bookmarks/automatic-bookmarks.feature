@bookmarks @domain
Feature: Automatic bookmarks
  Automatic bookmarks are created when playback starts and before a long skip or
  seek, the latest 20 per book are kept, and each behaviour can be turned off.

  @wip @PLY-503
  Scenario: Bookmark on play
    Given automatic bookmark on play is enabled
    When the user starts playback at 10:00
    Then an automatic bookmark at 10:00 is added

  @wip @PLY-503
  Scenario: Bookmark before a long seek
    Given automatic bookmark on skip is enabled
    When the user scrubs from 10:00 to 50:00
    Then an automatic bookmark at 10:00 is added

  @wip @PLY-503
  Scenario: Limit per book
    Given a book has 20 automatic bookmarks
    When another is created
    Then the oldest automatic bookmark is removed and manual bookmarks are untouched

  @wip @PLY-503
  Scenario: Disabled
    Given automatic bookmarks are off
    When the user starts playback
    Then no bookmark is created
