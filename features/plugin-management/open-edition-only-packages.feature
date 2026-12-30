@plugin-management @tooling
Feature: Audnexus in the built packages
  The check of the built packages holds the plugins of the two editions apart.

  Scenario: Packages of both editions
    Given packages of both editions for Android and for iPhone, with the plugins that each edition has
    When the built packages are checked
    Then the check passes for every package
    And the open packages hold the Audnexus package and the store packages do not

  Scenario: Audnexus in a store package
    Given packages of both editions for Android and for iPhone, with the plugins that each edition has
    And the Audnexus package was put into the store packages
    When the built packages are checked
    Then the check fails for every store package and names Audnexus
