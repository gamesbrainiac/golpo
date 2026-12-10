@plugin-author-docs @tooling
Feature: Capability guides
  There is one in-depth guide per capability with the same six sections and a
  complete worked example. The account, source, texts and combined guides add
  their own rules.

  @wip @REF-725
  Scenario: Guide has every section
    Given the six capability guides
    When the structure check runs over the six capability guides
    Then each has all six required sections and the check passes

  @wip @REF-705
  Scenario: Missing section
    Given the six capability guides
    When a guide has no common-mistakes section
    Then the structure check fails naming the guide and the section

  @wip @REF-725
  Scenario: Worked example is complete
    Given the six capability guides
    When an author copies a guide's worked example into a new project and runs build and test
    Then the plugin builds, passes its tests and passes the capability's conformance checks

  @wip @REF-707
  Scenario: Confirmation rule is stated
    Given the account guide
    When a reader looks up how to charge credits
    Then the guide states that the host shows the confirmation and that money purchases are unsupported

  @wip @REF-707
  Scenario: Callback address explained
    Given the account guide
    When a reader looks up which redirect address to register with a store
    Then the guide shows `host.auth.callbackUrl` and both flavour forms of the address

  @wip @REF-707
  Scenario: Refresh example is tested
    Given the account guide
    When the harness runs the guide's refresh example with an expired token fixture
    Then the plugin refreshes once and the rotated token is stored before use

  @wip @REF-706
  Scenario: Expiry guidance
    Given the source guide
    When a reader looks up what happens when a download URL expires
    Then the guide explains `expiresAt` and that the host asks the plugin for a fresh descriptor

  @wip @REF-706
  Scenario: Content key example is tested
    Given the source guide
    When the harness runs the guide's `contentKey` example
    Then the returned descriptor passes the source conformance checks

  @wip @REF-710
  Scenario: Gutenberg is the example
    Given the texts guide
    When the structure check reads the texts guide
    Then its worked example is the source of `plugins/org.golpo.gutenberg`, included from the repository and not copied

  @wip @REF-710
  Scenario: Unsupported format error
    Given the texts guide
    When a reader looks up what to do when a requested format is not offered
    Then the guide names the host error code to throw

  @wip @REF-711
  Scenario: Based on the reference plugin
    Given the combined-capabilities guide
    When the structure check reads the combined guide
    Then its code is included from `plugins/org.golpo.mockstore` and not copied

  @wip @REF-711
  Scenario: Fixture-only walkthrough
    Given the combined-capabilities guide
    When the guide's commands are run against recorded fixtures
    Then they pass without a running mock store or network access
