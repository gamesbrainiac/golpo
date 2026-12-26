@build-flavours @tooling
Feature: Both flavours are built and tested before a push
  The build check on the developer machine gives a separate result for each
  flavour, and a failure in either fails the check.

  @wip @OPN-114
  Scenario: Both flavours before a push
    Given a change to be pushed
    When the build check runs on it
    Then it reports a separate result for the store Android build and test run
    And it reports a separate result for the open Android build and test run

  @wip @OPN-114
  Scenario: Break only in open
    Given a change that breaks only the open flavour
    When the build check runs
    Then the build check fails
    And it names the open flavour
