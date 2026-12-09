@plugin-sandbox @domain
Feature: CPU time and wall-clock limits
  Each entry-point call has a CPU budget (waiting on host services is not
  counted) and a wall-clock deadline. Time is simulated where a scenario needs
  seconds to pass.

  @wip @PLG-216
  Scenario: Infinite loop is interrupted
    Given a plugin that runs the hostile fixture "infinite-loop"
    When the host calls "search" on the plugin
    Then the call fails with plugin-fault reason "cpu-limit" within 3 seconds
    And the app UI remains responsive

  @wip @PLG-216
  Scenario: Waiting on fetch does not consume CPU budget
    Given a plugin that runs the hostile fixture "slow-fetch"
    And the host fetch takes 5 seconds to respond
    When the host calls "search" on the plugin
    Then the call succeeds
    And the CPU time used is below the CPU budget

  @wip @PLG-216
  Scenario: Never-resolving promise times out
    Given a plugin that runs the hostile fixture "never-resolving-promise"
    When the host calls "getDetails" on the plugin
    Then the call fails with plugin-fault reason "timeout" after 30 seconds

  @wip @PLG-216
  Scenario: Pending fetch is aborted on timeout
    Given a plugin that runs the hostile fixture "pending-fetch"
    And the host fetch never responds
    When the host calls "search" on the plugin
    And the call times out
    Then the host aborts that request
    And the response is discarded

  @wip @PLG-421
  Scenario: Time waiting for the user is not counted
    Given the plugin is loaded
    When the host calls "signIn" on the plugin
    And the call opens a sign-in sheet
    And the user takes 5 minutes to sign in, including a two-factor code
    Then the call is not timed out
    And the deadline is paused while the host sheet waits for the user
