@playback-background @domain
Feature: System media controls
  The current book is published to the lock screen, notification shade and Control
  Centre, and their actions follow the configured skip intervals.

  Scenario: Metadata shown
    Given a book with cover art is playing
    When the lock screen is opened
    Then it shows title, author, chapter, cover and a scrubber

  Scenario: Skip from the lock screen
    Given skip forward is set to 30 seconds
    When the user taps skip forward on the lock screen
    Then the position advances 30 seconds

  Scenario: Skip follows a changed interval
    Given the user changed skip back to 20 seconds in settings
    When the user taps skip back on the media controls
    Then the position moves back 20 seconds and the control label says 20

  Scenario: Book without a cover
    Given a book with no cover
    When the media controls are shown
    Then a default Golpo artwork is used

  Scenario: Controls follow chapter changes
    Given playback crosses into the next chapter
    When the chapter changes
    Then the media controls update the chapter title and times
