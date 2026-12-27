@dev-environment @tooling
Feature: Podman only
  Containers are run with podman only.

  Scenario: Docker is never invoked
    When any make target or script in the repository runs
    Then no "docker" command is executed
