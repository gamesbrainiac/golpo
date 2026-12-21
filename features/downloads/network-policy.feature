@downloads @domain
Feature: Network policy
  Downloads wait for an allowed network, and losing it pauses rather than fails.

  @wip @SRD-311
  Scenario: Cellular blocks start
    Given a download manager with a fake transfer engine
    And the device is on cellular with Wi-Fi only on
    When a download is enqueued
    Then the entry shows "Waiting for Wi-Fi"
    And no transfer starts

  @wip @SRD-311
  Scenario: Wi-Fi arrives
    Given a download manager with a fake transfer engine
    And an entry shows "Waiting for Wi-Fi"
    When the device joins Wi-Fi
    Then waiting entries start without user action

  @wip @SRD-311
  Scenario: Per-plugin override
    Given a download manager with a fake transfer engine
    And the global setting is Wi-Fi only
    And the plugin "Mock Store" is set to "Any network"
    When a download of that plugin is enqueued on cellular
    Then the download proceeds on cellular

  @wip @SRD-311
  Scenario: Wi-Fi lost mid-file
    Given a download manager with a fake transfer engine
    And a Wi-Fi only download is transferring
    When Wi-Fi drops
    Then the partial data is kept
    And the entry shows "Waiting for Wi-Fi"

  @wip @SRD-311
  Scenario: One-off override
    Given a download manager with a fake transfer engine
    And an entry shows "Waiting for Wi-Fi"
    When the user taps "Download now on cellular" on that entry
    Then that entry proceeds on cellular once
    And the settings are unchanged

  @wip @SRD-311
  Scenario: Offline
    Given a download manager with a fake transfer engine
    And the device is offline
    When a download is enqueued
    Then the entry shows "Waiting for network"
    And no plugin call is made
