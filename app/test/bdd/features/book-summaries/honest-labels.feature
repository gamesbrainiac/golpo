# Generated copy of features/book-summaries/honest-labels.feature - do not edit; run tools/bdd/sync-features.sh
@book-summaries
Feature: Honest labels
  Every summary says that an AI made it and that it can be wrong, and names the model and how far in the book it reaches.

  @wip @widget
  Scenario: Label of a summary
    When a summary of the story so far is shown
    Then it names the model, the chapter it reaches and that it can be wrong
