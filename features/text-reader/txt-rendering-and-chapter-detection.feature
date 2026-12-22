@text-reader @domain
Feature: TXT rendering and chapter detection
  A TXT is split into paragraphs, hard-wrapped lines are reflowed and chapters are
  detected heuristically.

  Scenario: Chapter headings detected
    Given a TXT containing "CHAPTER I." through "CHAPTER XXVII."
    When the TXT is converted
    Then 27 text chapters are detected with those titles

  Scenario: Hard-wrapped lines are reflowed
    Given a TXT with lines wrapped at 72 columns
    When the TXT is converted
    Then each paragraph is one block without line breaks at column 72

  Scenario: No headings
    Given a TXT with no recognisable headings titled "Quiet Harbour"
    When the TXT is converted
    Then the whole text is one chapter titled "Quiet Harbour"
