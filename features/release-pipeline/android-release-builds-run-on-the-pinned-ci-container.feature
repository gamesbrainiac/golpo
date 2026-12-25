@release-pipeline @tooling
Feature: Android release builds run on the pinned CI container
  Mirrors the requirement "Android release builds run on the pinned CI container" of the release-pipeline spec.

  @wip @OPN-414
  Scenario: Build image is the pinned one
    When the Android release job starts
    Then it runs on the pinned executor image digest with the toolchain versions of the repository's pin files

  @wip @OPN-414
  Scenario: Docker is rejected
    When a release workflow step invokes `docker`
    Then the docker guard test fails
