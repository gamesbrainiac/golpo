@playback-background @domain
Feature: Android media notification
  On Android the notification shows the book, the chapter and author line, the cover,
  the output icon and a seek bar, with at most five actions; Add bookmark overflows.
  Rewind and forward use the configured intervals.

  @wip @PLY-211
  Scenario: Content and actions
    Given chapter 3 of a book by "Bram Stoker" plays on a Bluetooth device "Buds"
    When the media notification is expanded
    Then it shows the title, "Chapter 3 · Bram Stoker", the cover, the Bluetooth icon described as "Buds", a seek bar and the five actions

  @wip @PLY-211
  Scenario: Add bookmark from the notification
    Given a book is playing at 12:30
    When the user taps "Add bookmark" in the notification overflow
    Then a bookmark is created at 12:30 and playback continues

  @wip @PLY-211
  Scenario: Chapter actions
    Given playback is in chapter 3 of 10
    When the user taps next chapter in the notification
    Then playback moves to chapter 4 and the line reads "Chapter 4 · Author"

  @wip @PLY-211
  Scenario: First and last chapter
    Given playback is in the last chapter
    When the notification is shown
    Then the next chapter action is disabled

  @wip @PLY-211
  Scenario: Route changes
    Given the notification shows the Bluetooth icon for "Buds"
    When audio moves to the phone speaker
    Then the notification shows the phone icon
