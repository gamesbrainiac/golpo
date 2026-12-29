# Generated copy of features/book-summaries/your-own-ai-server.feature - do not edit; run tools/bdd/sync-features.sh
@book-summaries
Feature: Your own AI server
  The user enters the address of an AI server, an optional token and a model, tests the connection and can remove it all again.

  @wip @widget
  Scenario: A server on the home network
    When the user enters "http://192.168.1.20:11434/v1", leaves the token empty and tests the connection
    Then the models of that server are listed to choose from

  @wip @domain
  Scenario: Plain HTTP to the internet is refused
    When the user enters an http address that leads outside the home network
    Then nothing is sent and the user is told that this address needs HTTPS

  @wip @domain
  Scenario: The token goes to no other address
    Given an AI server with a token
    When the user changes the host of the server
    Then the token is removed and the new host receives none

  @wip @widget
  Scenario: Wrong token
    When the server refuses the token
    Then the user is told so, and the message does not contain the token
