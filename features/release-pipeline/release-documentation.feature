@release-pipeline @tooling
Feature: Release documentation
  Mirrors the requirement "Release documentation" of the release-pipeline spec.

  @wip @OPN-414
  Scenario: Documented dry run
    When the documented dry-run commands are executed
    Then they succeed

  @wip @OPN-414
  Scenario: Key loss section
    When the document is read
    Then it explains what loss of the signing key means for existing installs and what to do
