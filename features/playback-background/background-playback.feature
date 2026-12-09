@playback-background @domain
Feature: Background playback
  Playback continues when the app is backgrounded or the screen is locked, until
  the user pauses or the book ends.

  @wip @PLY-203
  Scenario: Lock the screen while playing
    Given a book is playing
    When the user locks the device
    Then audio continues without interruption

  @wip @PLY-203
  Scenario: Switch to another app
    Given a book is playing
    When the user opens another app that does not take audio focus
    Then audio continues

  @wip @PLY-203
  Scenario: Android notification keeps the service alive
    Given a book is playing on Android
    When the app is swiped from recents
    Then playback continues and the media notification remains
