@quality-gates @tooling
Feature: Merge conventions
  Mirrors the requirement "Merge conventions" of the quality-gates spec.

  @wip @FND-711
  Scenario: Pull request title not conventional
    When a pull request is titled "fixed stuff"
    Then the title check fails with an example of a valid title

  @wip @FND-708
  Scenario: Squash merge only
    When the repository settings script runs
    Then only squash merging is enabled and merged branches are deleted

  @wip @FND-712
  Scenario: Direct push to main is reported
    When a commit that belongs to no merged pull request is pushed to main
    Then the main pipeline opens an issue naming the commit
