@book-summaries
Feature: People and places found by Golpo
  For a book with an attached text Golpo SHALL find the people and places in the text heard so far by itself and list them, so that the user can ask about one without typing a name. Only names that occur in the text heard SHALL be listed.

  @wip @SUM-702 @domain
  Scenario: People and places are listed without typing
    When the story so far is made
    Then the people and places of the chapters heard are listed, each with a line that says who or what it is

  @wip @SUM-702 @domain
  Scenario: A name from later in the book
    When the model names someone who does not occur in the text heard so far
    Then that name is not listed

  @wip @SUM-702 @domain
  Scenario: One person with several names
    When the text heard calls one person "Jonathan" and "Mr. Harker" and the model joins them
    Then the list has one entry for that person

  @wip @SUM-702 @domain
  Scenario: The names cannot be read
    When the model answers with names that Golpo cannot read
    Then the summary of the chapter is kept and no name is made up
