@plugin-author-docs @tooling
Feature: Generated reference pages
  The reference pages come from the single source of truth (the types, the
  manifest schema and limits.json), are never edited by hand and are checked for
  drift.

  @wip @REF-712
  Scenario: Manifest reference is generated
    Given the generated reference pages
    When the manifest generator runs
    Then every manifest field appears with its type, whether it is required, its limits and its description

  @wip @REF-712
  Scenario: Hand edit detected
    Given the generated reference pages
    When a generated page is edited by hand
    Then the drift check fails

  @wip @REF-715
  Scenario: Error code reference
    Given the generated reference pages
    When the error code generator runs
    Then each code and each validation error code appears with its meaning and the host behaviour it triggers

  @wip @REF-716
  Scenario: Limits come from the shared file
    Given the limits and trust levels reference
    When a limit changes in `limits.json`
    Then regeneration changes the page and the drift check fails until the new page is committed

  @wip @REF-716
  Scenario: Trust levels explained
    Given the limits and trust levels reference
    When a reader opens the page
    Then it lists the two v1 trust levels, first-party and unverified, with how a plugin obtains each and what the user sees at install and at sign-in
