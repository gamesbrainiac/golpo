@book-details @domain
Feature: Details of a book
  The library keeps the narrators, series and number, description, publisher, release date, language and ISBN, each with its source.

  @wip @MET-203
  Scenario: Details from the file are kept
    When a file whose tags name a narrator and a series is imported
    Then the details of the book show both and name the file as their source
