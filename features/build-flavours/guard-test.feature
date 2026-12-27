@build-flavours @tooling
Feature: Guard test separates the flavours
  The guard scans built artefacts: the store build holds no open-only install
  code and the open build holds all of it.

  @wip @OPN-114
  Scenario: Store build is clean
    Given a clean store artefact
    When the guard test scans it
    Then it finds none of the open-only symbols
    And the guard test passes

  @wip @OPN-114
  Scenario: Open build has the features
    Given a complete open artefact
    When the guard test scans it
    Then it finds all the open-only symbols
    And the guard test passes

  @wip @OPN-114
  Scenario: Leak is detected
    Given a store artefact in which open-only code is reachable
    When the guard test scans it
    Then the guard test fails
    And it names the leaked symbol

  @wip @OSP-304
  Scenario: Unverified warning missing from a build
    Given an artefact of each flavour with the plugin install routes but without the unverified warning
    When the guard test scans both artefacts
    Then the guard test fails for each of them
    And it names the missing warning text
