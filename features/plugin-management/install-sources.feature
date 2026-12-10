@plugin-management @domain
Feature: Install sources and consent
  Packages are fetched over HTTPS only and validated before anything is
  staged; cancelling at consent leaves nothing behind.

  @wip @PLG-521
  Scenario: Non-HTTPS URL refused
    When the user installs from the package URL "http://plugins.example.test/store.golpo"
    Then the install is refused with the message "Plugins can only be downloaded over a secure connection"
    And no request is made to "plugins.example.test"

  @wip @PLG-513
  Scenario: Invalid package file
    Given a package file whose bundle hash does not match its manifest
    When the user installs from that package file
    Then the install is refused with the message "This plugin is damaged or has been tampered with"
    And the package error is "package.hash-mismatch"
    And the install offers no way to continue

  @wip @PLG-513
  Scenario: Cancel leaves no trace
    Given a valid package waiting at the consent step
    When the user cancels the install
    Then no plugin files, storage or settings remain for that plugin id
    And the installed plugin list is unchanged
