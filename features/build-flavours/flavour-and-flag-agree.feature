@build-flavours @tooling
Feature: The build defines of a flavour agree
  The flavour is one compile-time constant, GOLPO_FLAVOUR. Only the open flavour
  may name a releases repository; a build whose defines disagree does not compile.

  @wip @OSP-402
  Scenario: Flag and flavour agree
    When a build sets the "store" flavour together with a releases repository
    Then the build fails with an error naming the inconsistency
