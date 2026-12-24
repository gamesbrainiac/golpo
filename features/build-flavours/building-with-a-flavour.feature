@build-flavours @tooling
Feature: Building with a flavour
  Every build command names its flavour, store or open; a build without one, or
  with an unknown one, fails and lists the two valid flavours.

  @wip @OPN-114
  Scenario: Build with a flavour
    When a developer runs the build for the "open" flavour
    Then the app is produced with store-safe mode off and the open identity

  @wip @OPN-114
  Scenario: Build without a flavour
    When a build is started without naming a flavour
    Then the build fails with a message listing the flavours "store" and "open"

  @wip @OPN-114
  Scenario: Unknown flavour
    When a build names the flavour "beta"
    Then the build fails with a message listing the flavours "store" and "open"
