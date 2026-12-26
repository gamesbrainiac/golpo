@quality-gates @tooling
Feature: Pre-commit gate
  Mirrors the requirement "Pre-commit gate" of the quality-gates spec. The only check on commit is the
  secret scan (owner decision of 2026-12-26); needs lefthook and gitleaks installed, as make setup does.

  Scenario: Unformatted file
    When a contributor commits a Dart file that is not formatted
    Then the commit is accepted and nothing but the secret scan ran

  Scenario: Secret in staged content
    When staged content contains a string matching an API key pattern
    Then the commit is rejected and the file and line are reported without printing the secret

  Scenario: Bad commit message
    When the commit message is "fixed stuff"
    Then the commit is accepted, since the subject is checked only by the push report
