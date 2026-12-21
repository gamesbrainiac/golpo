# Generated copy of features/downloads/background-transfer-and-notifications-screen.feature - do not edit; run tools/bdd/sync-features.sh
@downloads @widget
Feature: Background transfer and notifications screen
  Notifications announce completion and the need for attention; denied permission never stops downloads.

  @wip
  Scenario: Completion notification
    Given a book finishes while the app is in the background
    When the finished notification is shown
    Then it reads "Dracula is ready"
    And tapping it opens the book

  @wip
  Scenario: Attention notification
    Given an entry needs the user for sign-in, storage or verification
    When the attention notification is shown
    Then one notification states the reason
    And tapping its body opens the Downloads tab

  @wip
  Scenario: Permission denied
    Given notification permission is denied
    When a download runs
    Then downloads continue
    And the Downloads tab shows a one-line "Notifications are off" hint

  @wip
  Scenario: Notification is labelled
    Given a screen reader is on
    When a screen reader reads the notification actions
    Then each action has a text label such as "Pause Dracula"
