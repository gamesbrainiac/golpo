@quality-gates @tooling
Feature: Change size limit
  Mirrors the requirement "Change size limit" of the quality-gates spec.

  @wip @FND-706
  Scenario: Oversized pull request
    When a pull request changes 1200 non-generated lines without the override label
    Then the pipeline fails with the line count and the limit
