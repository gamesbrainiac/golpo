# Generated copy of features/player-ui/mini-player.feature - do not edit; run tools/bdd/sync-features.sh
@player-ui @widget
Feature: Mini player
  The mini player sits above the tab bar, or beside the rail in landscape, whenever a book is loaded.

  @wip
  Scenario: Mini player appears
    Given no book is loaded
    When the user starts a book
    Then the mini player appears on every tab

  @wip
  Scenario: Mini player in landscape
    Given a phone in landscape with a book loaded
    When the Library tab is shown
    Then the mini player sits at the bottom of the content beside the rail and does not cover the rail

  @wip
  Scenario: Open from the mini player
    Given the mini player is visible
    When the user taps it
    Then the full-screen player opens

  @wip
  Scenario: Toggle from the mini player
    Given the mini player is visible and playing
    When the user taps its play/pause button
    Then playback pauses and the full-screen player does not open
