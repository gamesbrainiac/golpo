@plugin-sandbox @domain
Feature: No ambient authority
  The sandbox exposes only standard ECMAScript built-ins and the host API
  granted to the plugin. Evaluating strings gains no extra authority.

  @wip @PLG-216
  Scenario: File system is unreachable
    Given a plugin that runs the hostile fixture "filesystem-access"
    When the host calls "search" on the plugin
    Then every attempt throws a reference or type error
    And no file is read

  @wip @PLG-216
  Scenario: Ambient network is unreachable
    Given a plugin that runs the hostile fixture "ambient-network"
    When the host calls "search" on the plugin
    Then the identifiers "XMLHttpRequest" and "WebSocket" are undefined
    And the global "fetch" is not an ambient network primitive
    And no network connection is opened

  @wip @PLG-216
  Scenario: Dynamic code from the network is not loadable
    Given a plugin that runs the hostile fixture "remote-module-load"
    And the plugin may fetch from an allowlisted domain that serves JavaScript text
    When the host calls "search" on the plugin
    Then module loading is unavailable
    And the attempt throws

  @wip @PLG-216
  Scenario: Eval does not escalate
    Given a plugin that runs the hostile fixture "eval-escalation"
    When the host calls "search" on the plugin
    Then the evaluated code sees the same globals as the plugin
    And the attempt to reach host internals fails
