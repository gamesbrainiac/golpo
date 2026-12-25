@quality-gates @tooling
Feature: Build verification
  Mirrors the requirement "Build verification" of the quality-gates spec.

  @wip @FND-704
  Scenario: iOS build break
    When a pull request touching `app/ios` breaks the iOS build
    Then the iOS job fails

  @wip @FND-704
  Scenario: iOS job skipped for unrelated change
    When a pull request changes only documentation
    Then the iOS job is skipped
