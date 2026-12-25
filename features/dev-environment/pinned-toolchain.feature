@dev-environment @tooling
Feature: Pinned toolchain
  Tool versions are pinned in version-controlled files and a mismatch stops `make setup`.

  # The toolchain doctor (tools/doctor/doctor.sh) runs first in `make setup`.
  Scenario: Version mismatch
    When "make setup" runs with a Flutter version different from the pinned one
    Then it exits non-zero and prints the pinned version, the found version and how to switch
