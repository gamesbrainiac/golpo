@build-flavours @tooling
Feature: Flavours are documented
  docs/flavours.md documents both flavours, their build commands and the
  migration path, and every command in it runs as written.

  @wip @OPN-114
  Scenario: Documented commands run
    Given a clean checkout
    When the commands of docs/flavours.md are executed
    Then each command succeeds
    And each produces the artefact the document names
