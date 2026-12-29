@locate-by-listening @domain
Feature: Listening does not repeat itself
  What was just tried, or cannot work, is not tried again by itself.

  Scenario: Paused again after a cancel
    Given a recognition at 12:00 was cancelled because the listener left the app
    When the listener pauses at 12:05
    Then no recognition runs

  Scenario: File with an uncertain clock
    Given a book of several files, and the device cannot tell where in the first one the player is
    When the listener pauses twice in the first file and once in the second
    Then the device was asked once for the first file, and the place in the second is found
