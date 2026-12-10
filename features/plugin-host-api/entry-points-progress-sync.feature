@plugin-host-api @domain
Feature: Progress-sync contract
  Progress sync pushes only the plugin's own books and is deferred offline.

  @wip @PLG-414
  Scenario: Only the plugin's own books are pushed
    Given a library with books from "LibriVox" and "Mock Store"
    When progress sync runs for "Mock Store"
    Then pushProgress receives only "Mock Store" books

  @wip @PLG-414
  Scenario: Offline sync deferred
    Given a plugin declaring the capability "progress-sync"
    And the device has no connectivity
    When progress sync is due
    Then the host does not call the plugin
    And the host retries when connectivity returns
