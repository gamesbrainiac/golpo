# Generated copy of features/player-ui/accessible-scrubber.feature - do not edit; run tools/bdd/sync-features.sh
@player-ui @widget
Feature: Accessible scrubber
  The scrubber is an adjustable element that reads its position and changes by the skip interval.

  @wip
  Scenario: Read the value
    Given a screen reader is on
    When the scrubber is focused
    Then it speaks the elapsed and total chapter time

  @wip
  Scenario: Adjust by swipe
    Given the scrubber is focused and the forward interval is 30 seconds
    When the user swipes up
    Then the position moves 30 seconds forward
