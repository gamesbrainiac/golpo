@build-flavours @tooling
Feature: Building with a flavour
  Every build command names its flavour, store or open; a build without one, or
  with an unknown one, fails and lists the two valid flavours.

  # Needs a real build of the open flavour, so it runs by hand before every push: `make build-check` builds the open
  # Android and iOS apps and checks their identity. It is not part of make check (owner decision).
  @owner-run
  Scenario: Build with a flavour
    When a developer runs the build for the "open" flavour
    Then the app is produced as the open edition with the open identity

  Scenario: Build without a flavour
    When a build is started without naming a flavour
    Then the build fails with a message listing the flavours "store" and "open"

  Scenario: Unknown flavour
    When a build names the flavour "beta"
    Then the build fails with a message listing the flavours "store" and "open"
