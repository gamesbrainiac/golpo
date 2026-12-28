@plugin-sandbox @domain
Feature: Deterministic lifecycle, concurrency and cancellation
  A runtime moves through a fixed set of states, calls to one plugin are
  serialised with a bounded queue, plugins run independently of each other and
  any call can be cancelled. Time is simulated.

  Scenario: Missing entry point fails load
    Given a plugin that runs the hostile fixture "missing-entry-point"
    And the plugin declares capability "search"
    When the plugin is loaded
    Then loading fails with plugin-fault reason "missing-entry-point" naming "search"

  Scenario: Idle runtime is unloaded
    Given a plugin that runs the hostile fixture "well-behaved"
    And the plugin is loaded
    When the plugin receives no call for 5 minutes
    Then its runtime is disposed and its memory released
    And the next call reloads it

  Scenario: Top-level code limited at load
    Given a plugin that runs the hostile fixture "top-level-loop"
    When the plugin is loaded
    Then loading fails with plugin-fault reason "cpu-limit"
    And the plugin is marked as failed to load

  Scenario: Queue overflow fails fast
    Given a plugin that runs the hostile fixture "slow-call"
    When 6 calls are made to the plugin while its first call is still running
    Then 4 of them are queued
    And the 6th fails immediately with "rate-limited"

  Scenario: Slow plugin does not delay another plugin
    Given plugin "A" runs the hostile fixture "slow-call"
    And plugin "B" runs the hostile fixture "well-behaved"
    When plugin "A" is mid-way through a 20 second call
    And plugin "B" receives a "search" call
    Then plugin "B" starts its call without waiting for plugin "A"

  Scenario: Six hanging plugins do not lock out a seventh
    Given 6 plugins that each run the hostile fixture "slow-call"
    And plugin "B" runs the hostile fixture "well-behaved"
    When all of them hang in a search call and plugin "B" receives a search call
    Then the call of plugin "B" starts within 5 seconds
    And at most 6 runtimes are loaded
    And one hanging call fails with "rate-limited" and no plugin has a fault

  Scenario: User leaves the search screen
    Given a plugin that runs the hostile fixture "pending-fetch"
    And the host fetch never responds
    When the host calls "search" on the plugin
    And the caller cancels the call
    Then the call ends as cancelled
    And its pending fetches are aborted
    And any late result is discarded
