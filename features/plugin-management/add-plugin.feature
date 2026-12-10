@plugin-management @widget
Feature: Add plugin screen
  Outside App Store-safe mode a plugin can be installed from a scanned QR
  code; in safe mode only the built-in plugins are offered.

  @wip @PLG-611
  Scenario: Install from scanned QR code
    Given the Add plugin screen is open
    When the user scans a QR code with the package URL "https://plugins.example.org/mock-store.golpo"
    Then the host downloads and validates the package
    And the install consent screen is shown

  @wip @PLG-611
  Scenario: Sideload entry points hidden
    Given App Store-safe mode is on
    When the user opens "Add plugin"
    Then only the built-in plugins and "Restore built-in plugins" are shown
    And no link, QR or file option is shown
