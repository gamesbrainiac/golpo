@plugin-sdk @tooling
Feature: Author documentation is delivered with the SDK
  The SDK package carries the author documentation.

  @wip @REF-115
  Scenario: Documentation ships in the package
    When the SDK package contents are listed
    Then the documentation defined by plugin-author-docs is present
