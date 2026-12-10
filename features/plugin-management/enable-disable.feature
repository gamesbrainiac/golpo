@plugin-management @domain
Feature: Enable and disable
  Disabling stops all calls at once; enabling again keeps the account.

  @wip @PLG-513
  Scenario: Disable stops calls immediately
    Given an enabled plugin with a search in flight
    When the user switches the plugin off
    Then the in-flight call is cancelled
    And the plugin receives no further calls

  @wip @PLG-513
  Scenario: Re-enable keeps sign-in
    Given a signed-in account plugin that the user has switched off
    When the user switches the plugin back on
    Then the plugin's account status is unchanged
    And no new sign-in is required
