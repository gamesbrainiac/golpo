@book-summaries
Feature: Honest labels
  Every summary says that an AI made it and that it can be wrong, and names the model and how far in the book it reaches.

  @wip @SUM-305 @widget
  Scenario: Label of a summary
    When a summary of the story so far is shown
    Then it names the model, the chapter it reaches and that it can be wrong
