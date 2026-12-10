@plugin-librivox @tooling
Feature: LibriVox package and permissions
  The first-party LibriVox plugin declares search and source only, may reach
  only the catalogue and the archive's servers, and has no account.

  @wip @REF-209
  Scenario: Manifest validates
    Given the LibriVox plugin is loaded on the harness
    When the package is validated by the app and by the SDK
    Then both accept it, with trust level first-party and no secure-storage access in the permission summary

  @wip @REF-203
  Scenario: Archive download redirect is allowed
    Given the LibriVox plugin is loaded on the harness
    When a file URL on "archive.org" redirects to "https://ia800204.us.archive.org/"
    Then the host's per-hop check accepts the redirect because "*.us.archive.org" is declared

  @wip @REF-202
  Scenario: No account entry points
    Given the LibriVox plugin is loaded on the harness
    When the plugin is loaded
    Then the host offers no sign-in, credits or purchase options for it
