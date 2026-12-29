# Generated copy of features/player-ui/open-from-library.feature - do not edit; run tools/bdd/sync-features.sh
@player-ui @widget
Feature: Open the player from the library
  Library taps start or open playback and deleting a loaded book unloads it.

  Scenario: Tap a book in the library
    When the user taps a book row
    Then the book loads at its saved position, the mini player appears and the full-screen player opens

  Scenario: Resume from the highlighted tile
    When the user taps the highlighted tile of the library
    Then playback starts from the saved position

  Scenario: Book deleted while loaded
    Given a book is playing
    When the library deletes it
    Then playback stops and the mini player is hidden
