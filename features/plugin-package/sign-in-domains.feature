@plugin-package @domain
Feature: Declared sign-in domains
  An account plugin declares the hosts its sign-in sheet may open; no other
  plugin may declare them.

  @wip @PLG-118
  Scenario: Account plugin with sign-in domains
    Given a valid manifest
    And the manifest declares capabilities "account"
    And the manifest declares network permissions "*.mockstore.test"
    And the manifest declares sign-in domains "login.mockstore.test"
    When the manifest is validated
    Then validation passes
    And the plugin's sign-in domains record "login.mockstore.test"

  @wip @PLG-118
  Scenario: Account plugin without sign-in domains
    Given a valid manifest
    And the manifest declares capabilities "account"
    And the manifest declares no sign-in domains
    When the manifest is validated
    Then validation fails with error "manifest.inconsistent-permissions" for field "permissions.signIn"

  @wip @PLG-118
  Scenario: Sign-in domain outside the network permissions
    Given a valid manifest
    And the manifest declares capabilities "account"
    And the manifest declares network permissions "librivox.org"
    And the manifest declares sign-in domains "accounts.example.com"
    When the manifest is validated
    Then validation fails with error "manifest.invalid-permission" naming "accounts.example.com"

  @wip @PLG-118
  Scenario: Sign-in domains without account
    Given a valid manifest
    And the manifest declares capabilities "search"
    And the manifest declares sign-in domains "login.example.com"
    When the manifest is validated
    Then validation fails with error "manifest.inconsistent-permissions"
