@library-organization @domain
Feature: Mark finished and unfinished
  Books can be marked finished or unfinished from the library.

  @wip @LIB-310
  Scenario: Mark finished
    Given the library holds the book "Dune" at 42% progress
    When the user marks the book "Dune" finished
    Then the book "Dune" shows 100% progress
    And the book "Dune" is listed under the "Finished" filter

  @wip @LIB-310
  Scenario: Mark unfinished
    Given a book was marked finished at "10:00"
    When it is marked unfinished
    Then its position is "10:00" again
