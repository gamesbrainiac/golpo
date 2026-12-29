@build-flavours @tooling
Feature: Flavours are documented
  docs/flavours.md documents both flavours, their build commands and the
  migration path, and every command in it runs as written.

  # By hand: some of the commands need a device, the release key or the container image. The four builds, the guard and
  # the parity run are run before every push by `make build-check`; the release commands with the first release.
  @owner-run
  Scenario: Documented commands run
    Given a clean checkout
    When the commands of docs/flavours.md are executed
    Then each command succeeds
    And each produces the artefact the document names
