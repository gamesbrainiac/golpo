@dev-environment @tooling
Feature: Podman only, rootless and offline
  Containers are run with podman only.

  Scenario: Docker is never invoked
    When any make target or script in the repository runs
    Then no "docker" command is executed

  # Needs the pre-warmed image layer of FND-305 and a real podman with the network off.
  @host @wip @FND-305
  Scenario: Rootless and offline-tolerant
    When the image already exists and the host has no network
    Then "make container-check" still runs using cached dependencies inside the image
