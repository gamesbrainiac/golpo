# Generated copy of features/book-summaries/consent-before-text-is-sent.feature - do not edit; run tools/bdd/sync-features.sh
@book-summaries
Feature: Consent before text is sent
  Before the first request to an address the user sees which text goes to which address and agrees to it.

  @wip @widget
  Scenario: First summary with a new address
    When the user asks for a summary for the first time with this address
    Then no text is sent until the user has agreed
