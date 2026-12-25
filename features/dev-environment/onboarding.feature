@dev-environment @tooling
Feature: Onboarding documentation
  The README takes a new contributor from clone to a passing `make check`.

  # FND-309 completes the README and the docs-check marker this runs through.
  @host @wip @FND-309
  Scenario: Following the README
    When a contributor runs the README's setup commands in order on a supported host
    Then "make check" passes without undocumented steps
