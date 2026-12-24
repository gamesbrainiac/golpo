@build-flavours @tooling
Feature: CI builds and tests both flavours
  Every pull request gets a separate result for each flavour, and a failure in
  either fails the check.

  @wip @OPN-114
  Scenario: Both flavours on a pull request
    Given the CircleCI configuration
    When a pull request is opened
    Then CI reports a separate result for the store Android build and test run
    And CI reports a separate result for the open Android build and test run

  @wip @OPN-114
  Scenario: Break only in open
    Given a change that breaks only the open flavour
    When the pull request checks run
    Then the pull request check fails
    And it names the open flavour
