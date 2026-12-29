@book-summaries
Feature: Reading a summary aloud
  A summary can be read aloud by a voice of the device, offline and without a voice shipped by Golpo.

  @wip @SUM-401 @domain
  Scenario: The book goes on afterwards
    Given a book is playing
    When a summary is read aloud
    Then the book pauses, and plays on when the summary ends
