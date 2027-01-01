@book-summaries
Feature: An AI company instead of a server of one's own
  The company is reached at its own address, and what it refuses is told in plain words.

  @domain
  Scenario: The company refuses the request
    When the company answers that there were too many requests or no credit is left
    Then the user is told so in plain words and the message contains neither the key nor the answer
