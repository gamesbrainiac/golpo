@plugin-host-api @domain
Feature: Account contract
  getAccount() summarises the signed-in account; an expired session shows the
  account as signed out.

  @wip @PLG-414
  Scenario: Account summary after sign-in
    Given a signed-in account plugin with the display name "Ada", 3 credits and 12 owned books
    When the host requests the account
    Then the host receives signed-in true with the display name "Ada", 3 credits and 12 owned books

  @wip @PLG-414
  Scenario: Expired session
    Given a signed-in account plugin whose store rejects the stored token
    When the host requests the account
    Then the plugin rejects with auth-required
    And the host shows the account as signed out with the action "Sign in again"
