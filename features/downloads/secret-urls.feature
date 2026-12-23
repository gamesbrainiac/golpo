@downloads @domain
Feature: Files whose address carries a secret
  A link that holds the plugin's key goes only to that provider's hosts, is kept only as long as needed, and never shows in a log or on a screen.

  @wip @DBR-204
  Scenario: Redirect off the provider's hosts refused
    Given a download manager with a fake transfer engine
    And a file URL on "nexus-1.weur.tb-cdn.st" carries the registered key of "LibriVox"
    When that URL redirects to "archive.org"
    Then the hop is refused with "domain-not-allowed"
    And no request reaches "archive.org"
    And the file fails as for any refused redirect

  @wip @DBR-204
  Scenario: Redirect within the provider's hosts followed
    Given a download manager with a fake transfer engine
    And a file URL on "nexus-1.weur.tb-cdn.st" carries the registered key of "LibriVox"
    When that URL redirects to "nexus-2.weur.tb-cdn.st"
    Then the hop is followed

  @wip @DBR-206
  Scenario: Link gone after hand-off
    Given a download manager with a fake transfer engine
    And a download whose file URLs carry a token
    When the download is handed to the library
    Then no URL of it remains in the manager's memory
    And no URL of it remains in the Android request store
    And no URL of it remains in the iOS journal

  @wip @DBR-206
  Scenario: Link gone after cancel and plugin removal
    Given a download manager with a fake transfer engine
    And a download whose file URLs carry a token
    And a second such download of another plugin
    When the first download is cancelled
    And the plugin of the second download is removed while it runs
    Then no URL of either remains in the manager's memory
    And no URL of either remains in the Android request store

  @wip @DBR-207
  Scenario: Token absent everywhere
    Given a download manager with a fake transfer engine
    And a download whose file URL has "token=SENTINEL-7f3a"
    When the download succeeds, fails with 403, meets a refused redirect, and fails
    Then the sentinel appears in none of the three engines' logs
    And the sentinel appears in neither the plugin activity log nor its export
    And the sentinel appears in none of the Downloads tab texts and labels
    And the sentinel is not in a backup made afterwards
