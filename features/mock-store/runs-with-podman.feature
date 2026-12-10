@mock-store @tooling
Feature: Runs with podman only
  The mock store is built from a Containerfile and started with podman or from
  kube YAML; plain Node is allowed only for the macOS CI runner. Docker is never used.

  @wip @REF-403
  Scenario: Start with podman
    Given no mock store is running
    When a developer runs the documented podman command "make mock-store-up"
    Then the health endpoint answers within 10 seconds
    And the seeded catalogue can be queried

  @wip @REF-403
  Scenario: Start from kube YAML
    Given no mock store is running
    When the developer runs "podman kube play" with the provided YAML through "make mock-store-kube"
    Then the health endpoint answers within 10 seconds
    And the service listens on the documented port
    And the seeded catalogue can be queried

  @wip @REF-422
  Scenario: Plain Node on the macOS runner
    Given no mock store is running
    When the iOS end-to-end job runs "make mock-store-node" on the macOS runner
    Then the service starts without podman and answers its health endpoint within 10 seconds
    And the seeded catalogue can be queried

  @wip @REF-403
  Scenario: Docker is not used
    Given a mock store tree containing a docker command and a "Dockerfile"
    When the repository guardrail scans the mock store, its scripts and workflows
    Then the guardrail fails and names the docker command and the "Dockerfile"
