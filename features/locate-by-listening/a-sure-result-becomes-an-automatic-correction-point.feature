@locate-by-listening @domain
Feature: A sure result becomes an automatic correction point
  Only a sure result bends the estimate.

  @wip @LOC-503
  Scenario: Estimate is corrected on pause
    Given the estimate is 40 paragraphs behind the narrator
    When the listener pauses and the words are found once in the matched chapter
    Then the marker moves to the paragraph being read and later positions follow from there

  @wip @LOC-503
  Scenario: Words that occur twice
    Given the recognised words stand in two places of the text
    When the search ends
    Then the result is not sure and the estimate does not change

  @wip @LOC-503
  Scenario: Music, silence or an announcement
    Given the window holds only music, silence or words that are not in the text
    When the search ends
    Then the estimate does not change
