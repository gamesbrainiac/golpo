@plugin-host-api @domain
Feature: Credit balance monitoring
  The host records the credit balance around every acquisition and at each
  account refresh, and suspends a plugin whose balance drops without consent.

  @wip @PLG-423
  Scenario: Confirmed spend is expected
    Given an account plugin "Mock Store" with a balance of 3 credits
    When the balance drops to 2 after a confirmed 1-credit acquisition
    Then the plugin stays enabled
    And no alert is shown

  @wip @PLG-423
  Scenario: Unexplained drop suspends the plugin
    Given an account plugin "Mock Store" with a balance of 3 credits
    When the balance drops to 1 between two account refreshes with no acquisition
    Then the plugin is suspended
    And the user sees "Mock Store used 2 credits without your confirmation"

  @wip @PLG-423
  Scenario: Drop larger than confirmed
    Given an account plugin "Mock Store" with a balance of 5 credits
    When the user confirmed 1 credit and the balance afterwards is 3 lower
    Then the plugin is suspended
    And the alert names the 2 unconfirmed credits
