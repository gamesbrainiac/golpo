@plugin-author-docs @tooling
Feature: Security, publishing and troubleshooting guidance
  Authors learn how to handle secrets, what the sandbox forbids, how to package,
  sign, version and distribute a plugin without a registry, and how to fix
  validation failures.

  @wip @REF-717
  Scenario: Each prohibition has a reason
    Given the security and sandbox guidance
    When the sandbox page is checked
    Then every forbidden capability lists a reason and an alternative

  @wip @REF-717
  Scenario: Secret handling example
    Given the security and sandbox guidance
    When a reader follows the token storage guidance
    Then the example stores tokens through secure storage and logs only redacted values

  @wip @REF-718
  Scenario: Permission change on update
    Given the publishing guide
    When a reader looks up adding a network domain in a new version
    Then the guide explains that users are asked to consent again before the update applies

  @wip @REF-718
  Scenario: Review checklist is checkable
    Given the publishing guide
    When the checklist is read
    Then each item names the command or observable check that proves it

  @wip @REF-718
  Scenario: Publishing from a GitHub repository
    Given the publishing guide
    When a reader looks up how to distribute a plugin from their own repository
    Then the guide shows attaching the signed `.golpo` package to a release, what address listeners paste, how listeners receive later releases as updates, and that store builds only contain the bundled plugins

  @wip @REF-728
  Scenario: Publishing as two plain files
    Given the publishing guide
    When a reader looks up how to distribute a plugin from a repository without building a package archive
    Then the guide shows committing or attaching `manifest.json` and the bundle file, with `bundle.sha256` filled in, to the same directory or release, what link or repository address listeners paste, that a missing signature makes the plugin unverified, and that store builds do not offer this install path

  @wip @REF-719
  Scenario: Validation failure lookup
    Given the troubleshooting page
    When `golpo-plugin validate` reports an error code
    Then the troubleshooting page has an entry for that code with a fix

  @wip @REF-715
  Scenario: Missing troubleshooting entry
    Given the troubleshooting page
    When a validation error code has no troubleshooting entry
    Then the coverage check fails naming the code
