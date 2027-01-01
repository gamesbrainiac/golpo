@book-summaries
Feature: Your own AI server
  The user enters the address of an AI server, an optional token and a model, tests the connection and can remove it all again.

  @domain
  Scenario: Plain HTTP to the internet is refused
    When the user enters an http address that leads outside the home network
    Then nothing is sent and the user is told that this address needs HTTPS

  @domain
  Scenario: The token goes to no other address
    Given an AI server with a token
    When the user changes the host of the server
    Then the token is removed and the new host receives none

  @domain
  Scenario: The server refuses for now
    When the server answers that there were too many requests or no credit is left
    Then the user is told so in plain words and the message contains neither the token nor the answer
