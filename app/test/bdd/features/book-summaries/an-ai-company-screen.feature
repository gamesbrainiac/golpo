# Generated copy of features/book-summaries/an-ai-company-screen.feature - do not edit; run tools/bdd/sync-features.sh
@book-summaries @widget
Feature: An AI company on the screen
  The user chooses a company, enters only a key and a model, and the question before text is sent names the company.

  Scenario: A company needs only a key
    When the user chooses a company and enters a key
    Then no address is asked for, the key goes only to the address of the company, and the models that can chat are listed to choose from

  Scenario: The question names the company
    When the user is asked to agree to send text to a company
    Then the question before text is sent names the company

  Scenario: The key goes to no other provider
    When the user switches from a company with a key to another provider
    Then the key and the consent stay with the first source and the new provider receives neither
