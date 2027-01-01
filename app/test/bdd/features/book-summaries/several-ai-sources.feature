# Generated copy of features/book-summaries/several-ai-sources.feature - do not edit; run tools/bdd/sync-features.sh
@book-summaries @widget
Feature: Several AI sources
  The user SHALL be able to save several AI sources and choose the one that is used for all books. A key and a consent SHALL belong to one source and never be used for another.

  Scenario: Another source is chosen
    When two sources are saved and the user chooses the other one
    Then the next summary of any book is made with it, and the first one keeps its key

  Scenario: Each source needs its own consent
    When the user chooses a source they have not agreed to send text to
    Then Golpo asks before any text is sent to it

  Scenario: The source in use cannot be reached
    When the source in use cannot be reached and another one is saved
    Then the user is told so and nothing is sent to the other one

  Scenario: The server set up before is kept
    When Golpo is updated with a server already set up
    Then it is the source in use, with its key, model, context size and consent

  Scenario: A new source gets nothing of another
    When the user adds a source at another address beside one with a token
    Then the token and the consent stay with the first source and the new one receives neither
