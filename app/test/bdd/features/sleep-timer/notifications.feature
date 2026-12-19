# Generated copy of features/sleep-timer/notifications.feature - do not edit; run tools/bdd/sync-features.sh
@sleep-timer @widget
Feature: Sleep timer notifications
  Android shows a countdown notification in the last 5 minutes of an active timer
  with the actions "Add 10 min" and "Turn off"; iOS posts a notification when the
  timer has paused playback. Neither shows while the notification type is off.

  @wip
  Scenario: Android countdown appears
    Given the platform is Android
    And a timer is running
    And the sleep timer notification type is on
    When 5 minutes remain on the timer
    Then a countdown notification shows "5 minutes left" with "Add 10 min" and "Turn off"

  @wip
  Scenario: Add 10 min from the background
    Given the countdown notification is shown
    And the app is in the background
    When the user taps the notification action "Add 10 min"
    Then the timer gains 10 minutes, any fade is cancelled and the countdown updates

  @wip
  Scenario: Turn off from the background
    Given the countdown notification is shown
    And the screen is locked
    When the user taps the notification action "Turn off"
    Then the timer is cancelled, the notification goes away and playback continues

  @wip
  Scenario: Notification ends with the timer
    Given the countdown notification is shown
    When the timer fires
    Then the countdown notification is removed

  @wip
  Scenario: iOS notified after the pause
    Given the app runs on iOS
    And the sleep timer notification type is on
    And a timer is running on the book "Dracula"
    When the timer pauses playback while the app is in the background
    Then a notification "Sleep timer paused Dracula" is posted

  @wip
  Scenario: Tapping the iOS notification
    Given the iOS notification is shown
    When the user taps the notification
    Then the player opens paused at the stopped position

  @wip
  Scenario: Type turned off
    Given the sleep timer notification type is off
    When a timer enters its final minutes and later fires
    Then no notification is shown on either platform and the timer still works

  @wip
  Scenario: Actions are accessible
    Given a screen reader is on
    And the countdown notification is shown with 4 minutes left
    When the countdown notification is inspected
    Then it reads "Sleep timer, 4 minutes left" and the actions "Add 10 minutes" and "Turn off sleep timer"
