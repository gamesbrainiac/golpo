@playback-background @domain
Feature: Notification permission
  Android 13 and later is asked for the notification permission at the first play;
  playback goes on, with controls on the lock screen only, when it is denied.

  @wip @PLY-207
  Scenario: First play asks for permission
    Given Android 13 and the permission was never requested
    When the user starts playback for the first time
    Then the permission prompt is shown once

  @wip @PLY-207
  Scenario: Permission denied
    Given the user denied the notification permission
    When a book plays in the background
    Then audio continues and no further prompts appear during playback

  @wip @PLY-213
  Scenario: Lock-screen controls with permission denied
    Given the notification permission is denied
    When a book plays and the device is locked
    Then the lock-screen controls still show and work for play, pause, seek and skip

  @wip @PLY-213
  Scenario: Denied on iOS
    Given iOS and notification permission was never granted
    When a book plays and the device is locked
    Then the lock screen card works and no permission prompt is shown for it
