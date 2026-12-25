@agent-workflow @tooling
Feature: Jev for cheap judgments
  The helper asks Jev typed questions and decisions are made in code. These scenarios run only
  against a stubbed Jev endpoint on localhost: never the real service, never a real API key.

  @wip @FND-610
  Scenario: Log triage
    When a check fails with a 2,000 line log and the agent asks the helper which lines explain the failure
    Then the helper returns the ranked relevant lines and the failure class with probabilities, and the agent reads only those lines

  @wip @FND-610
  Scenario: Unsettled answer
    When Jev's probability for a yes/no judgment falls between 0.3 and 0.7
    Then the helper reports the judgment as unsettled and the agent falls back to reading the source material itself

  @wip @FND-609
  Scenario: Jev unavailable
    When the API key is missing or the call fails
    Then the helper exits with a distinct error code and the agent proceeds without it, logging that it did

  @wip @FND-611
  Scenario: No secrets or personal data sent
    When the helper is given input containing a detected secret
    Then it refuses to send the request and reports the reason
