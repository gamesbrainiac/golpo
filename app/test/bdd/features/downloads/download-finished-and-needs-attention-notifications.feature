# Generated copy of features/downloads/download-finished-and-needs-attention-notifications.feature - do not edit; run tools/bdd/sync-features.sh
@downloads @widget
Feature: Download finished and needs-attention notifications
  Finished and attention notifications carry one action that deep-links to the fix.

  @wip
  Scenario: Play from the notification
    Given a book finished while the app is in the background
    When the user taps "Play" on the notification
    Then the book starts playing
    And the notification is dismissed

  @wip
  Scenario: Attention action deep-links
    Given an entry needs sign-in for the plugin "LibriVox"
    When the user taps "Sign in" on the notification
    Then the plugin sign-in screen opens
    And the entries resume after success

  @wip
  Scenario: Other fixes
    Given an entry stopped for low storage
    When the user taps "Manage storage" on the notification
    Then the storage management screen opens

  @wip
  Scenario: Finished downloads are grouped
    Given 5 titles finish within a few minutes
    When the notifications are shown
    Then one group summary "5 audiobooks are ready" is shown with the titles listed
    And the later notifications make no sound

  @wip
  Scenario: Attention notifications are coalesced
    Given 3 entries need the same plugin sign-in
    When the attention notification is shown
    Then one notification covers all 3 entries
    And it has one "Sign in" action

  @wip
  Scenario: No private content on the lock screen
    Given the device is locked
    When any download notification or Live Activity is shown
    Then it contains titles and counts only
    And it never contains an account name, email or plugin message

  @wip
  Scenario: Offline action
    Given the device is offline
    When the user taps "Play" on a finished notification
    Then the downloaded book plays from the device
