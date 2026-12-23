# Generated copy of features/downloads/storage-checks-screen.feature - do not edit; run tools/bdd/sync-features.sh
@downloads @widget
Feature: Storage checks screen
  The storage shortfall is read in plain words.

  Scenario: Storage message is accessible
    Given a screen reader is on
    And the Downloads tab shows an entry that needs 1.2 GB more
    When a screen reader focuses the entry
    Then it reads the shortfall in plain words, such as "Needs 1.2 gigabytes more"

  @SRD-341
  Scenario: Try again for an entry waiting for storage
    Given the Downloads tab shows "Dracula" waiting for storage
    When the user taps "Try again" beside "Manage storage"
    Then free space is read again and the entry resumes if it now fits
    And the action is at least 48 points and is spoken with the book's title

  @SRD-341
  Scenario: Waiting for storage is rechecked on a timer
    Given a real download pipeline with an entry waiting for storage
    When space is freed without a platform announcement and the recheck interval passes
    Then the entry leaves waiting by itself, and the timer stops once no entry waits for storage

  @SRD-341
  Scenario: Free space is read again when the tab is shown
    Given the Downloads tab shows "Dracula" waiting for storage
    When the Downloads tab is shown again or the app returns to the foreground
    Then free space is read again and the footer's figure and any waiting entry follow it
