@dev-environment @tooling
Feature: Podman dev container
  The dev image is built with podman and runs the gates against the working tree.

  @host
  Scenario: Containerised check on a clean host
    When a contributor with only podman and make installed runs "make container-check"
    Then the image is built if absent and "make check" runs inside it against the working tree
    And the exit code of the inner command is returned
