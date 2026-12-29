# Generated copy of features/book-summaries/your-own-ai-server-screen.feature - do not edit; run tools/bdd/sync-features.sh
@book-summaries
Feature: Your own AI server on the screen
  The user enters the address of an AI server, an optional token and a model, tests the connection and can remove it all again.

  @wip @widget
  Scenario: A server on the home network
    When the user enters "http://192.168.1.20:11434/v1", leaves the token empty and tests the connection
    Then the models of that server are listed to choose from

  @wip @widget
  Scenario: Wrong token
    When the server refuses the token
    Then the user is told so, and the message does not contain the token
