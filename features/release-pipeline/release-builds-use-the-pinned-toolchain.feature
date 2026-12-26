@release-pipeline @tooling
Feature: Release builds use the pinned toolchain
  Mirrors the requirement "Release builds use the pinned toolchain" of the release-pipeline spec.

  @wip @OPN-414
  Scenario: Toolchain is the pinned one
    When a release build starts with a tool whose version differs from the repository's pin files
    Then the build stops and names the tool, its version and the pinned version

  @wip @OPN-414
  Scenario: Docker is rejected
    When a release step invokes `docker`
    Then the docker guard test fails
