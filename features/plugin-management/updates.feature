@plugin-management @domain
Feature: Updates with permission re-consent
  An update that changes what a plugin can access waits for approval while
  the old version keeps running; the publisher key and version are checked.

  @wip @PLG-513
  Scenario: Update with no permission change
    Given an installed signed plugin
    When an update from the pinned key keeps the same capabilities and domains
    Then the update can be applied with a single confirmation and no permission step

  @wip @PLG-513
  Scenario: Update adds a domain
    Given an installed signed plugin that is running
    When an update adds the network domain "analytics.example.com"
    Then the permission change lists "New: can contact analytics.example.com"
    And the old version keeps running until the update is approved

  @wip @PLG-513
  Scenario: Update signed by a different key
    Given an installed signed plugin
    When an update with the same id is signed by a different publisher key without a valid rotation statement
    Then the update is refused with the message "This update is from a different publisher"
    And the installed version is unchanged

  @wip @PLG-513
  Scenario: Version downgrade refused
    Given an installed signed plugin at version "1.2.0"
    When an update package has the version "1.1.0"
    Then the update is refused as a downgrade
    And the installed version is unchanged
