@build-flavours @tooling
Feature: Building with a flavour
  Every build command names its flavour, store or open; a build without one, or
  with an unknown one, fails and lists the two valid flavours.

  # Stays deferred: it needs a real build of the open flavour. `make guard-flavours` builds both release APKs and
  # checks their identity and markers before each push; it is not part of make check (owner decision).
  @wip @OPN-114
  Scenario: Build with a flavour
    When a developer runs the build for the "open" flavour
    Then the app is produced as the open edition with the open identity

  Scenario: Build without a flavour
    When a build is started without naming a flavour
    Then the build fails with a message listing the flavours "store" and "open"

  Scenario: Unknown flavour
    When a build names the flavour "beta"
    Then the build fails with a message listing the flavours "store" and "open"
