@quality-gates @tooling
Feature: Dependency and licence audit
  Mirrors the requirement "Dependency and licence audit" of the quality-gates spec.

  Scenario: Disallowed licence
    When a change adds a dependency with a licence not on the approved list
    Then the audit fails and names the package and licence

  @wip @FND-705
  Scenario: New advisory for an existing dependency
    When the audit finds a new high severity advisory for an existing dependency
    Then the audit fails and names the dependency and the advisory
