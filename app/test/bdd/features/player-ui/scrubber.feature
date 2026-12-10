# Generated copy of features/player-ui/scrubber.feature - do not edit; run tools/bdd/sync-features.sh
@player-ui @widget
Feature: Scrubber
  The scrubber shows times, previews while dragging and seeks only on release.

  @wip
  Scenario: Drag preview
    Given a book is playing
    When the user drags the scrubber
    Then the times show the drag target and playback seeks on release

  @wip
  Scenario: Position updates while playing
    Given the user is not dragging
    When audio advances
    Then the scrubber and times update at least once per second

  @wip
  Scenario: Remaining time uses speed
    Given speed is 1.5×
    When the remaining times are shown
    Then they are divided by 1.5
