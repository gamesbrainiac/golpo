@playback-background @domain
Feature: Media control accessibility
  The custom controls and the text of the Golpo notification are labelled for screen
  readers.

  @wip @PLY-213
  Scenario: Notification actions are labelled
    Given a screen reader is on and the notification is shown
    When the actions are inspected
    Then each has a spoken label that includes the interval for skip actions

  @wip @PLY-213
  Scenario: Custom actions are labelled
    Given a screen reader is on and the media notification is shown
    When the add bookmark and chapter actions are inspected
    Then they read "Add bookmark", "Previous chapter" and "Next chapter"

  @wip @PLY-213
  Scenario: Notification content is readable
    Given a screen reader is on
    When the media notification is focused
    Then it reads the title, chapter, author and play state as one sentence
