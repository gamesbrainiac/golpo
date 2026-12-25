@quality-gates @tooling
Feature: Fast feedback
  Mirrors the requirement "Fast feedback" of the quality-gates spec.

  @wip @FND-709
  Scenario: Cached run
    When a pull request changes one Dart file and caches are warm
    Then the required non-iOS checks complete in under 10 minutes
