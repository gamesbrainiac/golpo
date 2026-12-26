@quality-gates @tooling
Feature: Build verification
  Mirrors the requirement "Build verification" of the quality-gates spec.

  @wip @FND-704
  Scenario: iOS build break
    When a change touching `app/ios` breaks the iOS build
    Then the build check fails and names iOS

  @wip @FND-704
  Scenario: iOS build skipped for unrelated change
    When a change touches only documentation
    Then the build check reports the iOS build as skipped
