# Generated copy of features/locate-by-listening/only-the-books-own-audio-only-on-the-device-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: Only the book's own audio, only on the device
  The seconds before the position, from the book's own file, and no server.

  Scenario: No recognition on the device means none
    Given the system could recognise the language only through a server
    When the listener pauses with the Text tab showing
    Then nothing is recognised, and the last attempts say that the device cannot do it
