@quality-gates @tooling
Feature: Pre-commit gate
  Mirrors the requirement "Pre-commit gate" of the quality-gates spec.

  @wip @FND-502
  Scenario: Unformatted file
    When a contributor commits a Dart file that is not formatted
    Then the commit is rejected and the message names the file and the command that fixes it

  @wip @FND-503
  Scenario: Secret in staged content
    When staged content contains a string matching an API key pattern
    Then the commit is rejected and the file and line are reported without printing the secret

  @wip @FND-504
  Scenario: Bad commit message
    When the commit message is "fixed stuff"
    Then the commit is rejected with an example of a valid message
