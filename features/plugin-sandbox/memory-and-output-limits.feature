@plugin-sandbox @domain
Feature: Memory, output and data-only limits
  A plugin cannot exhaust the heap or stack, and what it returns to the host
  is bounded plain data that the host never executes.

  @wip @PLG-216
  Scenario: Unbounded allocation is stopped
    Given a plugin that runs the hostile fixture "allocation-bomb"
    When the host calls "search" on the plugin
    Then the call fails with plugin-fault reason "memory-limit"
    And the app process is still running

  @wip @PLG-216
  Scenario: Deep recursion is stopped
    Given a plugin that runs the hostile fixture "deep-recursion"
    When the host calls "search" on the plugin
    Then the call fails with plugin-fault reason "memory-limit"
    And no native stack overflow occurs

  @wip @PLG-216
  Scenario: Oversized search result rejected
    Given a plugin that runs the hostile fixture "oversized-output"
    When the host calls "search" on the plugin
    Then the call fails with plugin-fault reason "output-limit"
    And no results are delivered from it

  @wip @PLG-216
  Scenario: Deeply nested object rejected
    Given a plugin that runs the hostile fixture "deep-nesting"
    When the host calls "search" on the plugin
    Then the call fails with plugin-fault reason "output-limit"
    And host memory use stays below 100 MB

  @wip @PLG-216
  Scenario: Getter trap is not executed by the host
    Given a plugin that runs the hostile fixture "getter-trap"
    When the host calls "search" on the plugin
    Then the plugin's getter is not invoked by the host
    And the call fails with plugin-fault reason "invalid-output"

  @wip @PLG-216
  Scenario: Cyclic result rejected
    Given a plugin that runs the hostile fixture "cyclic-result"
    When the host calls "search" on the plugin
    Then the call fails with plugin-fault reason "invalid-output"
