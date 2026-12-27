# Generated copy of features/plugin-management/add-plugin.feature - do not edit; run tools/bdd/sync-features.sh
@plugin-management @widget
Feature: Add plugin screen
  In both editions a plugin can be installed from a link, a scanned QR code
  or a file, after the same warnings.

  Scenario: Install from scanned QR code
    Given the Add plugin screen is open
    When the user scans a QR code with the package URL "https://plugins.example.org/mock-store.golpo"
    Then the host downloads and validates the package
    And the install consent screen is shown

  @extra
  Scenario: Link and file entry points in the store edition
    Given the store edition offers its plugins and none is installed
    When the user opens "Add plugin"
    Then each offered plugin shows its name, a sentence about it and an Install button
    And a link field and a package file button are shown below the offered plugins

  @extra
  Scenario: Unsigned package file in the store edition
    Given the store edition offers its plugins and none is installed
    And an unsigned plugin package
    When the user opens "Add plugin"
    And the user chooses the package file "mock-store.golpo"
    Then it shows the warning "Unverified plugin — Golpo cannot confirm who made this"
    And Install is disabled until the user ticks "I understand the risk"
