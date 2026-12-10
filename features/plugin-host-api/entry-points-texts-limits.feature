@plugin-host-api @domain
Feature: Texts are subject to the common limits
  Text entry points run under the same sandbox limits, error taxonomy,
  rate-limit back-off and capability gating as every other entry point.

  @wip @PLG-418
  Scenario: Rate limit on text search
    Given a plugin declaring the capability "texts"
    When searchTexts throws rate-limited with a retry delay of 30 seconds
    Then the host does not call searchTexts on that plugin again for 30 seconds
    And getTextDownload remains callable

  @wip @PLG-418
  Scenario: Hostile text plugin
    Given a plugin whose searchTexts loops forever, returns a 3 MB result or returns 10000 items
    When the host searches texts for "dracula" on the first page
    Then the call is cut off or truncated under the sandbox and output limits
    And the plugin's other entry points stay unaffected
    And the failure is reported as plugin-fault

  @wip @PLG-418
  Scenario: Offline text search
    Given a plugin declaring the capability "texts"
    And the device has no connectivity
    When the user searches for texts
    Then the host reports network reason "offline" for that plugin without a plugin call
