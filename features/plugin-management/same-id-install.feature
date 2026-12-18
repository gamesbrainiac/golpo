@plugin-management @domain
Feature: Installing a plugin id that is already installed
  A package whose id matches an installed plugin is always an update of that
  plugin, whatever its source: the publisher key must match, an unsigned
  package never replaces a signed plugin and data is never inherited by a
  fresh install.

  @wip @PLG-530
  Scenario: Unsigned package with the id of a signed plugin
    Given an installed signed plugin that has stored data
    When the user opens an unsigned package whose id equals that plugin
    Then the same-id install is refused with the message "This plugin is already installed from a different publisher"
    And the installed plugin and its data are unchanged

  @wip @PLG-530
  Scenario: Different key for an installed id
    Given an installed signed plugin that has stored data
    When a link install delivers a package signed by a different key for that plugin id
    Then the same-id install is refused with the message "This update is from a different publisher"

  @wip @PLG-530
  Scenario: Same key for an installed id
    Given an installed signed plugin
    When a file install delivers a newer version signed by the pinned key
    Then the host shows the package as an update of the installed plugin
    And the permission changes are listed when there are any
