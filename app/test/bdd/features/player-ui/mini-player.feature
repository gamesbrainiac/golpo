# Generated copy of features/player-ui/mini-player.feature - do not edit; run tools/bdd/sync-features.sh
@player-ui @widget
Feature: Mini player
  The mini player sits above the tab bar, or beside the rail in landscape, whenever a book is loaded.

  Scenario: Mini player appears
    Given no book is loaded
    When the user starts a book
    Then the mini player appears on every tab

  Scenario: Mini player in landscape
    Given a phone in landscape with a book loaded
    When the Library tab is shown
    Then the mini player sits at the bottom of the content beside the rail and does not cover the rail

  Scenario: The library goes on under the mini player
    Given a library longer than the screen with a book loaded
    When the user scrolls the library to its end
    Then tiles went on under the mini player and the last one ends above it

  Scenario: Open from the mini player
    Given the mini player is visible
    When the user taps it
    Then the full-screen player opens

  Scenario: Toggle from the mini player
    Given the mini player is visible and playing
    When the user taps its play/pause button
    Then playback pauses and the full-screen player does not open

  Scenario: Mini player with large text on a narrow phone
    Given a phone 360 points wide at 200% text with a book loaded
    When the Library tab is shown
    Then the mini player's cover and play/pause button are 54 points and every control is inside the window
    And a library tile can be tapped above the mini player
