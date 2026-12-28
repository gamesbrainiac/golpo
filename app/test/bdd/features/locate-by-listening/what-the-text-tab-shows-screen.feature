# Generated copy of features/locate-by-listening/what-the-text-tab-shows-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: What the Text tab shows
  Quiet on a pause, a clear answer on a tap.

  Scenario: Listening and found
    When the listener chooses "Find my place" and the place is found
    Then the ear shows that it is listening and then the found state, the text goes to the place and no Undo is offered

  Scenario: Not sure
    Given the text is following the audio
    When the listener chooses "Find my place" and the result is not sure
    Then the ear shows the not found state and nothing has moved

  Scenario: Quiet when nothing was found on pause
    When a pause starts a recognition that finds nothing
    Then no message is shown, the ear is as it was and nothing has moved
