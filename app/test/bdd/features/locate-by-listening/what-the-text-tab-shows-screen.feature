# Generated copy of features/locate-by-listening/what-the-text-tab-shows-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: What the Text tab shows
  Quiet on a pause, a clear answer on a tap.

  @wip
  Scenario: Listening and found
    When the listener chooses "Find my place" and the place is found
    Then the Text tab says "Listening..." and then "Place found", the text goes to the place and Undo is offered

  @wip
  Scenario: Not sure
    When the listener chooses "Find my place" and the result is not sure
    Then the Text tab says that the place was not found and that trying again a little later can help, and nothing has moved

  @wip
  Scenario: Quiet when nothing was found on pause
    When a pause starts a recognition that finds nothing
    Then no message is shown and nothing has moved

  @wip
  Scenario: Undo
    Given a place was found by listening
    When the listener chooses Undo
    Then the estimate is as it was before
