# Generated copy of features/locate-by-listening/what-the-text-tab-shows-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: What the Text tab shows
  No button and no message: the text goes to the place.

  Scenario: Found on pause
    Given the text is following the audio
    When a pause finds the place
    Then the text goes to the place, and no button and no Undo is offered

  Scenario: Quiet when nothing was found on pause
    When a pause starts a recognition that finds nothing
    Then no message is shown and nothing has moved
