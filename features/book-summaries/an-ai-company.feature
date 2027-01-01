@book-summaries
Feature: An AI company instead of a server of one's own
  The user chooses a company, enters only a key and a model, and the key goes to no other address.

  @domain
  Scenario: The key goes to no other provider
    Given an AI company with a key
    When the user switches to another provider
    Then the key and the consent are removed and the new provider receives none

  @domain
  Scenario: The company refuses the request
    When the company answers that there were too many requests or no credit is left
    Then the user is told so in plain words and the message contains neither the key nor the answer
