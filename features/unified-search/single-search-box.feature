@unified-search @domain
Feature: Single search box over all sources
  One query is sent to the library and to every enabled plugin that can search,
  all at once; plugins that are off, unable to search or excluded are skipped.

  @wip @SRD-104
  Scenario: Query fans out to all eligible sources
    Given the library contains the book "Dracula"
    And the enabled search plugins "Fast Store" and "Slow Store"
    When the user searches "dracula"
    Then the library and the plugins "Fast Store" and "Slow Store" each receive "dracula" once
    And all three calls start before any of them finishes

  @wip @SRD-104
  Scenario: Ineligible plugins are skipped
    Given the enabled search plugin "Fast Store"
    And a disabled search plugin "Dormant Store"
    And an enabled plugin "Ledger Store" that declares only the account capability
    When the user searches "dracula"
    Then the plugins "Dormant Store" and "Ledger Store" receive no search call
    And the search state has no section and no filter chip for "Dormant Store" or "Ledger Store"

  @wip @SRD-108
  Scenario: Excluded plugin is skipped
    Given the enabled search plugin "Fast Store"
    And "Include in search" is switched off for "Fast Store"
    When the user searches "dracula"
    Then the plugin "Fast Store" receives no search call
    And the search state has no section for "Fast Store"
