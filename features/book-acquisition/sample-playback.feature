@book-acquisition @widget
Feature: Sample playback
  An allowlisted sample is played by the host preview player, which never touches
  the library, progress or the book queue.

  @wip @SRD-211
  Scenario: Sample plays
    Given a book is playing
    And the book detail screen of "Dracula" from "Mock Store" is open with the sample "https://samples.example.org/dracula.mp3"
    When the user taps "Play sample"
    Then the sample streams with the controls "Pause sample" and play
    And the current book is paused

  @wip @SRD-211
  Scenario: Off-allowlist sample hidden
    Given the book detail screen of "Dracula" from "Mock Store" is open with the sample "https://elsewhere.example/dracula.mp3"
    Then no sample control is shown

  @wip @SRD-211
  Scenario: Sample failure
    Given the book detail screen of "Dracula" from "Mock Store" is open with a sample that cannot load
    When the user taps "Play sample"
    Then the sample control shows "Sample unavailable"
    And the rest of the screen is unaffected

  @wip @SRD-211
  Scenario: Sample is accessible
    Given a screen reader is on
    And the book detail screen of "Dracula" from "Mock Store" is open with the sample "https://samples.example.org/dracula.mp3"
    When a screen reader focuses the sample control
    Then it reads "Play sample of Dracula"
    And the sample control has a target of at least 44 points
