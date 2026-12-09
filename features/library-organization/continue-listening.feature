@library-organization @widget
Feature: Continue listening card
  The most recently played unfinished book is offered at the top of the library.

  @wip @LIB-314
  Scenario: Card shows last played
    Given the last played book is "Dune" at 42% progress
    When the library is opened
    Then the continue-listening card shows the cover of "Dune"
    And the continue-listening card shows the text "Dune"
    And the continue-listening card shows the text "42%"
    And the continue-listening card has a resume control

  @wip @LIB-314
  Scenario: No unfinished book played
    Given the library has the book "Dune" at 100% progress
    When the library is opened
    Then the continue-listening card is not shown

  @wip @LIB-314
  Scenario: Last played book deleted
    Given the last played book is "Dune" and the book "Emma" was played before it
    When the book "Dune" is deleted
    Then the continue-listening card shows the text "Emma"

  @wip @LIB-314
  Scenario: Resume starts playback
    Given the last played book is "Dune" at 42% progress
    When the user taps the resume control
    Then the player is asked to play "Dune" from its saved position
    And the player opens

  @wip @LIB-314
  Scenario: Resume control labelled
    Given the last played book is "Dune" at 42% progress
    When a screen reader focuses the resume control
    Then the screen reader announces "Resume Dune"
    And the resume control is at least 44 points high and wide
