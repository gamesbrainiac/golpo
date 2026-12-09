@plugin-sandbox @domain
Feature: One isolated context per plugin
  Each plugin runs in its own JavaScript runtime and heap. Nothing is shared
  between plugins, and no plugin can address another plugin or the library.

  @wip @PLG-216
  Scenario: Globals do not leak between plugins
    Given plugin "A" runs the hostile fixture "globals-leak-writer"
    And plugin "B" runs the hostile fixture "globals-leak-reader"
    When plugin "A" is called at "search" and then plugin "B" is called at "search"
    Then plugin "B" observes undefined for "globalThis.shared"

  @wip @PLG-216
  Scenario: Prototype pollution stays contained
    Given plugin "A" runs the hostile fixture "prototype-pollution"
    And plugin "B" runs the hostile fixture "prototype-pollution-probe"
    When plugin "A" is called at "search" and then plugin "B" is called at "search"
    Then objects in plugin "B" and its host-provided results have no "polluted" property

  @wip @PLG-216
  Scenario: No handle to other plugins
    Given a plugin that runs the hostile fixture "enumerate-globals"
    When the host calls "search" on the plugin
    Then the reachable globals and host objects match the allowlist snapshot
    And none of them addresses another plugin or the library
