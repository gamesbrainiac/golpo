@plugin-management @domain
Feature: Updates for plugins installed from a link
  A plugin remembers the repository address or package URL it came from and
  checks it for a newer version; nothing installs without the user's tap and
  every update obeys the publisher key, downgrade and re-consent rules.

  @wip @PLG-518
  Scenario: New release in the repository
    Given a plugin installed from the repository "https://github.com/acme/store-plugin" at version "1.2.0"
    When the fake release server's latest release of that repository contains version "1.3.0"
    And the host checks that plugin for updates
    Then the plugin is reported as having an update available
    And the installed version is still "1.2.0"

  @wip @PLG-518
  Scenario: Update from a link applies re-consent
    Given a plugin installed from the repository "https://github.com/acme/store-plugin" at version "1.2.0"
    And the fake release server's latest release of that repository adds the network domain "analytics.example.com"
    When the user taps Update
    Then the permission change lists "New: can contact analytics.example.com"
    And the old version keeps running until the update is approved

  @wip @PLG-519
  Scenario: Unsigned plugin update
    Given an unsigned plugin installed from the repository "https://github.com/acme/store-plugin" at version "1.2.0"
    When the user taps Update
    Then the full consent request is shown again with the warning "Golpo cannot confirm this update is from the same author"
    And the risk tick is required

  @wip @PLG-518
  Scenario: Signed plugin update with a different key
    Given a signed plugin installed from the repository "https://github.com/acme/store-plugin" at version "1.2.0"
    When the fake release server's latest release is signed by a different publisher key without a valid rotation statement
    And the user taps Update
    Then the update is refused with the message "This update is from a different publisher"
    And the installed version is unchanged

  @wip @PLG-518
  Scenario: Update checks can be turned off
    Given a plugin installed from the repository "https://github.com/acme/store-plugin" at version "1.2.0"
    When the user turns off "Check for updates" for that plugin
    And the host runs its update checks
    Then no request is made to the plugin's update source

  @wip @PLG-517
  Scenario: Installed from a file
    Given a plugin installed from a package file
    When the host looks up the update source of that plugin
    Then the plugin has no update source
    And the plugin states that updates must be installed by hand

  @wip @PLG-613
  Scenario: Update source disclosed
    Given a package reached from the repository address "https://github.com/acme/store-plugin"
    When the consent request is built for the install
    Then it states that Golpo will contact "https://github.com/acme/store-plugin" to look for updates
