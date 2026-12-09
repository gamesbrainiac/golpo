@player-ui @widget
Feature: Mini player
  The mini player sits above the tab bar, or beside the rail in landscape, whenever a book is loaded.

  @wip @PLY-306
  Scenario: Mini player appears
    Given no book is loaded
    When the user starts a book
    Then the mini player appears on every tab

  @wip @PLY-314
  Scenario: Mini player in landscape
    Given a phone in landscape with a book loaded
    When the Library tab is shown
    Then the mini player sits at the bottom of the content beside the rail and does not cover the rail

  @wip @PLY-306
  Scenario: Open from the mini player
    Given the mini player is visible
    When the user taps it
    Then the full-screen player opens

  @wip @PLY-306
  Scenario: Toggle from the mini player
    Given the mini player is visible and playing
    When the user taps its play/pause button
    Then playback pauses and the full-screen player does not open
