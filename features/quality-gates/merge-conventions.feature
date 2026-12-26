@quality-gates @tooling
Feature: Merge conventions
  Mirrors the requirement "Merge conventions" of the quality-gates spec.

  @wip @FND-707
  Scenario: Commit subject not conventional
    When a commit to be pushed has the subject "fixed stuff"
    Then the push report fails with an example of a valid subject

  @wip @FND-708
  Scenario: Squash merge only
    When the repository settings script runs
    Then only squash merging is enabled and merged branches are deleted
