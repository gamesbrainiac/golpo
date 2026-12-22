@chapter-matching @widget
Feature: Leaving follow mode
  Scrolling or navigating by hand stops following until the user turns it back on.

  @wip @TXT-311
  Scenario: Navigate to another chapter
    When the user picks chapter 10 in the text contents while audio is in chapter 4
    Then the reader shows chapter 10 and the "Estimated position" indicator is shown as off
