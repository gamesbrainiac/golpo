@downloads @domain
Feature: A preparing download is a Downloads entry, rules
  The preparing entry is kept in the download queue store, becomes the downloading entry without a
  duplicate, and keeps the cap, failure and network rules of the download step (design D15).

  @wip @DBR-704
  Scenario: Preparing becomes downloading without a duplicate
    Given a download step for "LibriVox" with a fake clock
    And the download step is showing "Preparing download"
    When the next getDownload returns a descriptor the host accepts
    Then the preparing entry keeps its id and book id and is queued with its files
    And the queue holds one entry for that title

  @wip @DBR-704
  Scenario: Second Download tap while preparing
    Given a download step for "LibriVox" with a fake clock
    And the download step is showing "Preparing download"
    When the download of that title is started again
    Then the queue holds one entry for that title
    And one poll runs for that title

  @wip @DBR-704
  Scenario: Cap passed while the app was closed
    Given a download step for "LibriVox" with a fake clock
    And the download step is showing "Preparing download"
    When the app is opened again 31 minutes after the first preparing answer and getDownload still answers preparing
    Then exactly one getDownload call is made after opening
    And the entry needs attention with "This is taking longer than usual" and the fixes "Try again", "Plugin settings" and "Remove"

  @wip @DBR-704
  Scenario: Try again after the cap
    Given a download step for "LibriVox" with a fake clock
    And the preparing entry of "LibriVox" needs attention with "This is taking longer than usual"
    When "Try again" is chosen for that entry
    Then the entry of that title is shown as preparing
    And one getDownload call is made for that title at once, without a tap
    And the 30 minute cap starts again

  @wip @DBR-704
  Scenario: Failure while preparing
    Given a download step for "LibriVox" with a fake clock
    And the download step is showing "Preparing download"
    When the next getDownload fails with "network"
    Then the entry needs attention with the fixes "Try again" and "Plugin settings"

  @wip @DBR-704
  Scenario: Preparing with Wi-Fi only on cellular
    Given a download step for "LibriVox" with a fake clock
    And the device is on cellular with Wi-Fi only on
    And the download step is showing "Preparing download"
    When 30 seconds pass on the acquisition clock
    Then getDownload has been called again
    When the next getDownload returns a descriptor the host accepts
    Then the entry waits for Wi-Fi
