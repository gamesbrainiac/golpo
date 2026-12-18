@plugin-management @domain
Feature: Unsigned release of a signed plugin
  A repository that starts publishing unsigned packages cannot replace a
  plugin that was installed signed.

  @wip @PLG-519
  Scenario: Unsigned release of a signed plugin
    Given a signed plugin installed from the repository "https://github.com/acme/store-plugin" at version "1.2.0"
    When the fake release server's latest release is unsigned
    And the user taps Update
    Then the update is refused with the message "This update is not signed by the plugin's publisher"
    And the installed version keeps running
