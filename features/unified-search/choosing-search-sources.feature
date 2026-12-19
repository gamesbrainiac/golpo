@unified-search @domain
Feature: Choosing search sources
  The include-in-search choice per plugin defaults to on and is kept across
  restarts.

  @wip @SRD-108
  Scenario: Toggle persists
    Given the enabled search plugin "Mock Store"
    When "Include in search" is switched off for "Mock Store"
    And the app restarts for search
    Then "Include in search" for "Mock Store" is off
    And the plugin "Mock Store" is excluded from the next search
