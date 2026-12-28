@locate-by-listening @domain
Feature: A sure result becomes an automatic correction point
  Only a sure result bends the estimate.

  Scenario: Estimate is corrected on pause
    Given the estimate is 40 paragraphs behind the narrator
    When the listener pauses and the words are found once in the matched chapter
    Then the estimated place moves to the paragraph being read and later positions follow from there

  Scenario: Last words of a chapter
    Given the narrator says the last words of a chapter 26 seconds before its audio ends, notes that are not read follow in the text, and a place was found 7 seconds earlier
    When the listener pauses there and chooses "Find my place"
    Then the estimate is at the last word that was said and stays there until the audio chapter ends

  Scenario: Words that occur twice
    Given the recognised words stand in two places of the text
    When the search ends
    Then the result is not sure and the estimate does not change

  Scenario: Music, silence or an announcement
    Given the window holds only music, silence or words that are not in the text
    When the search ends
    Then the estimate does not change
