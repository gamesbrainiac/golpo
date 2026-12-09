@playback-background @domain
Feature: Headset and Bluetooth buttons
  Media buttons toggle, play, pause and move between chapters; a double press of
  toggle acts as next.

  @wip @PLY-205
  Scenario: Single press toggles
    Given a book is playing and a headset is connected
    When the user presses the headset button once
    Then playback pauses

  @wip @PLY-205
  Scenario: Next track button
    Given a Bluetooth remote with a next button
    When the user presses next
    Then playback moves to the next chapter

  @wip @PLY-205
  Scenario: Press with no book loaded
    Given no book has ever played
    When a play button is pressed on a headset
    Then the most recently listened book starts, or nothing happens when there is none
