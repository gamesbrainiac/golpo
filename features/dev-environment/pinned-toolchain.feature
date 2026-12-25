@dev-environment @tooling
Feature: Pinned toolchain
  Tool versions are pinned in version-controlled files and a mismatch stops `make setup`.

  # The doctor does not exist yet; FND-302 builds it and writes the steps.
  @wip @FND-302
  Scenario: Version mismatch
    When "make setup" runs with a Flutter version different from the pinned one
    Then it exits non-zero and prints the pinned version, the found version and how to switch
