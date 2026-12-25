# Generated copy of features/downloads/preparing-entry.feature - do not edit; run tools/bdd/sync-features.sh
@downloads @widget
Feature: A preparing download is a Downloads entry
  A download that its source is still preparing is listed in Downloads with the provider's name and
  progress, inside fixed host sentences, and does not depend on the book screen (design D15).

  @wip
  Scenario: Preparing entry with the provider's progress
    Given the "LibriVox" book screen is open
    And getDownload of "LibriVox" answers preparing with provider "Premiumize" and progress 0.42
    When the user taps "Download" on the book screen
    And the user opens the Downloads tab
    Then the Active section lists the title with "Preparing download"
    And the preparing entry shows "Sent to Premiumize. Preparing: 42%"
    And the preparing entry's progress bar is at 42 percent
    And the preparing entry shows "Waiting less than a minute"
    And the preparing entry offers "Cancel"

  @wip
  Scenario: Preparing entry without progress
    Given the "LibriVox" book screen is open
    And getDownload of "LibriVox" answers preparing with provider "TorBox" and no progress or stage
    When the user taps "Download" on the book screen
    And the user opens the Downloads tab
    Then the preparing entry shows "Sent to TorBox. Waiting for it to prepare the files."
    And the preparing entry's progress bar is indeterminate

  @wip
  Scenario: Preparing entry without a provider name
    Given the "LibriVox" book screen is open
    And getDownload of "LibriVox" answers preparing with no preparing detail
    When the user taps "Download" on the book screen
    And the user opens the Downloads tab
    Then the preparing entry shows "LibriVox is preparing this download."

  @wip
  Scenario: Preparing entry updates at each poll
    Given the "LibriVox" book screen is open
    And getDownload of "LibriVox" answers preparing with provider "Premiumize" and progress 0.42, then with progress 0.6
    When the user taps "Download" on the book screen
    And the user opens the Downloads tab
    And 30 seconds pass
    Then the preparing entry shows "Sent to Premiumize. Preparing: 60%"

  @wip
  Scenario: Leaving the book screen keeps the entry
    Given the "LibriVox" book screen is open
    And getDownload of "LibriVox" answers preparing with provider "Premiumize" and progress 0.42
    When the user taps "Download" on the book screen
    And the user leaves the book screen
    And 60 seconds pass
    Then the Downloads tab lists the preparing entry of the title
    And getDownload of "LibriVox" has been called 3 times

  @wip
  Scenario: Cancel a preparing entry in Downloads
    Given the "LibriVox" book screen is open
    And getDownload of "LibriVox" answers preparing with provider "Premiumize" and progress 0.42
    When the user taps "Download" on the book screen
    And the user opens the Downloads tab
    And the user taps "Cancel" on the preparing entry
    Then the Downloads tab lists no entry for the title
    And no further getDownload call is made

  @wip
  Scenario: Preparing while offline
    Given the "LibriVox" book screen is open
    And getDownload of "LibriVox" answers preparing with provider "Premiumize" and progress 0.42
    When the user taps "Download" on the book screen
    And the user opens the Downloads tab
    And the device goes offline for 60 seconds
    Then the preparing entry shows "Offline. Golpo will check again when you are back online."
    And getDownload of "LibriVox" has been called 1 times
    When the device comes back online
    Then getDownload of "LibriVox" has been called 2 times

  @wip
  Scenario: Preparing entry not in notifications
    Given a "LibriVox" download is preparing with provider "Premiumize" and another title is transferring
    When the queue-summary notification is built
    Then the notification names only the transferring title
    And the notification counts nothing for the preparing title
    And the notification contains no provider name
