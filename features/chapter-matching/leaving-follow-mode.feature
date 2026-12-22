@chapter-matching @domain
Feature: Leaving follow mode
  Scrolling or navigating by hand stops following until the user turns it back on.

  Scenario: Scroll within the chapter
    When the user scrolls within text chapter 4 while audio is in chapter 4
    Then following stops, the text stays where the user scrolled and the indicator is shown as off

  Scenario: Following stays off across chapter changes
    Given the reader is not following
    When audio enters chapter 5
    Then the reader does not move
