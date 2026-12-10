@plugin-management @domain
Feature: Revocation
  The first-party-signed revocation list shipped with the app can disable a
  plugin version, works offline and is never replaced by a tampered copy.

  @wip @PLG-513
  Scenario: Revoked plugin disabled
    Given an installed plugin that is enabled
    When an app update ships a revocation list marking that version as revoked for "malicious behaviour"
    Then the plugin is disabled and its toggle is locked
    And the plugin's disabled reason reads "Disabled by Golpo: malicious behaviour"

  @wip @PLG-513
  Scenario: Revocation status survives offline
    Given an installed plugin that a revocation list has disabled
    And the device is offline
    When the app restarts
    Then the plugin remains disabled

  @wip @PLG-513
  Scenario: Tampered revocation list
    Given a last verified revocation list that revokes a plugin
    When the shipped revocation list fails verification against the first-party key
    Then the host keeps the last verified list
    And the failure is reported in the app log
    And no plugin that the last verified list revokes is loaded
