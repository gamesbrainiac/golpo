@plugin-gutenberg @tooling
Feature: Gutenberg package and permissions
  The plugin declares only the texts capability, reaches only the Project
  Gutenberg hosts, needs no secure storage and ships signed with the
  first-party key.

  @wip @TXT-413
  Scenario: Manifest validates
    Given the Gutenberg plugin is loaded on the harness
    When the Gutenberg package is validated by the app and by the SDK
    Then both accept the Gutenberg package, with trust level first-party and no secure-storage access in the permission summary

  @wip @TXT-405
  Scenario: No audiobook entry points
    Given the Gutenberg plugin is loaded on the harness
    When the Gutenberg entry points are probed
    Then the host offers it only for text search and text download, never for audiobook search, sign-in or credits
