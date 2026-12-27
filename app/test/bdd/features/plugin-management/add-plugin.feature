# Generated copy of features/plugin-management/add-plugin.feature - do not edit; run tools/bdd/sync-features.sh
@plugin-management @widget
Feature: Add plugin screen
  Outside App Store-safe mode a plugin can be installed from a scanned QR
  code; in safe mode only the plugins from Golpo are offered.

  Scenario: Install from scanned QR code
    Given the Add plugin screen is open
    When the user scans a QR code with the package URL "https://plugins.example.org/mock-store.golpo"
    Then the host downloads and validates the package
    And the install consent screen is shown

  Scenario: Sideload entry points hidden
    Given App Store-safe mode is on
    When the user opens "Add plugin"
    Then only the plugins from Golpo are offered, without "Restore built-in plugins"
    And no link, QR or file option is shown

  @extra @wip
  Scenario: Link and file entry points in the store edition
    Given the store edition offers its plugins and none is installed
    When the user opens "Add plugin"
    Then each offered plugin shows its name, a sentence about it and an Install button
    And a link field and a package file button are shown below the offered plugins

  @extra @wip
  Scenario: Unsigned package file in the store edition
    Given the store edition offers its plugins and none is installed
    And an unsigned plugin package
    When the user opens "Add plugin"
    And the user chooses the package file "mock-store.golpo"
    Then it shows the warning "Unverified plugin — Golpo cannot confirm who made this"
    And Install is disabled until the user ticks "I understand the risk"
