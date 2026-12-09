@plugin-host-api @domain
Feature: Host API surface and versioning
  Each plugin sees one frozen host object that holds only the members its
  declared API minor, permissions and capabilities allow.

  @wip @PLG-302
  Scenario: Host object is frozen
    Given the plugin is loaded
    When the plugin assigns "host.fetch = myFetch" or adds a property to the host object
    Then the assignment has no effect
    And the host's own calls are unaffected

  @wip @PLG-302
  Scenario: Plugin sees its negotiated version
    Given the host supports API "1.2"
    And a plugin declares apiVersion "1.0"
    When the plugin reads "host.apiVersion"
    Then it reads "1.0"

  @wip @PLG-307
  Scenario: Secure storage absent without permission
    Given a plugin without the "secureStorage" permission
    When the plugin reads "host.secureStorage"
    Then it is undefined

  @wip @PLG-408
  Scenario: Sign-in absent without the account capability
    Given a plugin that does not declare the "account" capability
    When the plugin reads "host.auth"
    Then it is undefined
    And no sign-in sheet can be opened by that plugin
