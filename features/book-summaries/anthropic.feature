@book-summaries
Feature: Anthropic through its own API
  Anthropic does not speak the protocol of the other companies, so Golpo speaks the one of Anthropic, under the same rules.

  @domain
  Scenario: A summary from Anthropic
    Given Anthropic is set up with a key and a model
    When a summary is asked for
    Then the instruction and the text go to its Messages API with the key, and the text of the answer is the summary

  @domain
  Scenario: Anthropic gives no complete answer
    When Anthropic declines to answer or stops at the limit
    Then there is no summary and the user is told which of the two it was
