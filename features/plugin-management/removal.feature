@plugin-management @domain
Feature: Removal with data wipe
  Removing a plugin erases everything it stored but keeps the books it
  downloaded.

  @wip @PLG-513
  Scenario: Remove wipes plugin data
    Given a signed-in account plugin with keychain, storage, cookie and log entries
    When the user confirms removal of the plugin
    Then no keychain entry, storage entry, cookie or log for that plugin id remains

  @wip @PLG-513
  Scenario: Remove keeps downloaded books
    Given a plugin with two downloaded books
    When the user confirms removal of the plugin
    Then both books remain playable in the library

  @wip @PLG-513
  Scenario: Remove while offline
    Given a signed-in account plugin
    And the device is offline
    When the user confirms removal of the plugin
    Then the local data is wiped
    And the user is told that the store session could not be signed out remotely
