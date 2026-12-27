@plugin-management @domain
Feature: Ids of the first-party plugins are reserved
  Nobody but Golpo can publish a plugin under the id of a bundled plugin,
  whether or not that plugin is installed.

  @wip @OSP-104
  Scenario: Stranger's package with a Golpo plugin id
    Given LibriVox is bundled with the app and not installed
    When the user opens an unsigned package whose id is "org.golpo.librivox"
    Then the install is refused with the message "This plugin uses the id of a Golpo plugin, but it was not made by Golpo"
    And no consent screen was shown and nothing of that package is stored

  @wip @OSP-104
  Scenario: Golpo's own package from a link
    Given LibriVox is bundled with the app and not installed
    When the user installs a first-party-signed package with the id "org.golpo.librivox" from a link
    Then the consent screen shows that package with the "Golpo" badge
