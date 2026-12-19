@unified-search @domain
Feature: Offline behaviour
  Without connectivity only the library is searched; plugins are queried again
  when connectivity returns.

  @wip @SRD-109
  Scenario: Offline search is library only
    Given the library contains the book "Dracula"
    And the enabled search plugin "Mock Store"
    And the device is offline
    When the user searches "dracula"
    Then only library results are shown
    And no plugin receives a search call
    And the offline banner reads "You are offline. Showing your library only."

  @wip @SRD-109
  Scenario: Plugins resume on reconnect
    Given the enabled search plugin "Mock Store"
    And the device is offline
    And the user searched "dracula"
    When connectivity returns
    Then the plugin "Mock Store" is queried for "dracula" without user action

  @wip @SRD-105
  Scenario: Connectivity lost mid-query
    Given the enabled search plugin "Mock Store" that rejects with "network" and the reason "offline"
    And the enabled search plugin "Fast Store"
    When the user searches "dracula"
    Then the section of "Mock Store" shows "Offline"
    And the section of "Fast Store" holds results
