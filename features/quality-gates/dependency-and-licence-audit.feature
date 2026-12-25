@quality-gates @tooling
Feature: Dependency and licence audit
  Mirrors the requirement "Dependency and licence audit" of the quality-gates spec.

  @wip @FND-507
  Scenario: Disallowed licence
    When a pull request adds a dependency with a licence not on the approved list
    Then the pipeline fails and names the package and licence

  @wip @FND-705
  Scenario: New advisory on main
    When the weekly audit finds a new high severity advisory for an existing dependency
    Then the scheduled run fails and opens or updates a tracking issue
