@release-pipeline @tooling
Feature: Release notes drafted from commits and approved by the owner
  Mirrors the requirement "Release notes drafted from commits and approved by the owner" of the release-pipeline spec.

  Scenario: Grouped draft
    Given a release repository whose last stable release tag is "v0.3.0"
    And a commit "feat: add a sleep timer"
    And a commit "fix: stop the skip button jumping"
    And a commit "chore: update a tool"
    When the change-list draft is made
    Then the draft lists "add a sleep timer" under "New"
    And the draft lists "stop the skip button jumping" under "Fixed"
    And the draft does not mention "update a tool"
    And the draft is marked as not approved

  Scenario: Breaking change flagged
    Given a release repository whose last stable release tag is "v0.3.0"
    And a commit "feat!: change how the library is stored"
    And a commit with a footer "BREAKING CHANGE: old backups no longer open"
    When the change-list draft is made
    Then the draft lists "change how the library is stored" under "Breaking changes"
    And the draft lists "old backups no longer open" under "Breaking changes"
    And the draft names the version bump it needs

  Scenario: Breaking change while the major version is 0
    Given a release repository whose last stable release tag is "v0.3.0"
    And a commit "fix!: rename the setting"
    When the change-list draft is made
    Then the draft says the release needs "at least a MINOR bump"

  Scenario: Breaking change after version 1
    Given a release repository whose last stable release tag is "v1.2.0"
    And a commit "fix!: rename the setting"
    When the change-list draft is made
    Then the draft says the release needs "a MAJOR bump"

  Scenario: Maintenance-only release
    Given a release repository whose last stable release tag is "v0.3.0"
    And a commit "chore: update a tool"
    And a commit "test: cover the timer"
    And a commit "docs(openspec): tick a task"
    And a merge commit
    When the change-list draft is made
    Then the draft lists no change
    And the draft says it is a maintenance release

  Scenario: Message outside the convention
    Given a release repository whose last stable release tag is "v0.3.0"
    And a commit "Fixed the thing somehow"
    When the change-list draft is made
    Then the run succeeds
    And the draft lists "Fixed the thing somehow" under "Other"

  Scenario: Ticket numbers and merge commits left out
    Given a release repository whose last stable release tag is "v0.3.0"
    And a commit "feat: add a sleep timer (OPN-403)"
    And a merge commit
    When the change-list draft is made
    Then the draft lists "add a sleep timer" under "New"
    And the draft does not mention "OPN-403"
    And the draft does not mention "Merge branch"

  Scenario: Commit text made harmless
    Given a release repository whose last stable release tag is "v0.3.0"
    And a commit "feat: [click](https://evil.example/x) <script>x</script> @everyone \u001b[31mred and **bold**"
    When the change-list draft is made
    Then the draft holds no link, no markup and no working mention
    And the draft holds no control character

  Scenario: Draft refused
    Given a draft notes file
    When the notes file is checked
    Then the check is refused saying the file is "NOT APPROVED"
    And the refusal says the owner approves it by hand

  Scenario: Notes changed after approval
    Given an approved notes file
    When the notes file is edited
    And the notes file is checked
    Then the check is refused saying the file "was changed after the owner approved it"

  Scenario: Notes file missing
    Given no notes file
    When the notes file is checked
    Then the check is refused saying the file "is missing"
    And the refusal says to make a draft with "make release-notes-draft"

  Scenario: Approval needs the owner at a terminal
    Given a draft notes file whose text was rewritten
    When the approval command runs without a terminal
    Then the approval is refused and the notes file is still a draft
