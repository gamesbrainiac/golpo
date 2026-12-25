@release-pipeline @tooling
Feature: Changelog from Conventional Commits
  Mirrors the requirement "Changelog from Conventional Commits" of the release-pipeline spec.

  @wip @OPN-414
  Scenario: Grouped notes
    When commits include `feat:`, `fix:` and `chore:` messages
    Then the notes list features and fixes in separate groups and omit chores

  @wip @OPN-414
  Scenario: Breaking change
    When a commit carries a `!` or a `BREAKING CHANGE:` footer
    Then the notes list it under breaking changes and the release requires a minor bump while the major version is 0 and a major bump otherwise

  @wip @OPN-414
  Scenario: Non-conforming commit
    When a commit message since the last tag is not a Conventional Commit
    Then the changelog step fails naming the commit
