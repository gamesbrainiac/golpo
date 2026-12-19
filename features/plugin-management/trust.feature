@plugin-management @domain
Feature: Trust levels
  A package is either first-party (signed by the Golpo key) or unverified;
  an unknown publisher key is pinned for later updates.

  Scenario: First-party badge
    Given a package signed by the Golpo first-party key
    When the host classifies the package trust
    Then the trust level is first-party with the label "Golpo"

  Scenario: Signed by an unknown key
    Given a package signed by a publisher key that is not the first-party key
    When the host classifies the package trust
    Then the trust level is unverified with the warning
    And the publisher key is pinned for later updates of that plugin id
