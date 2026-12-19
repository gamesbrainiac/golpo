@sleep-timer @domain
Feature: End of chapter
  The "End of chapter" option stops playback exactly when the current chapter ends,
  also when the speed changes on the way.

  @wip @PLY-403
  Scenario: Stop at chapter end
    Given end of chapter is selected and 4 minutes remain in the chapter
    When the chapter ends
    Then playback stops and the next chapter does not start

  @wip @PLY-403
  Scenario: Speed change keeps the target
    Given end of chapter is selected
    When the user changes the speed to 2.0
    Then playback still stops at the chapter end
