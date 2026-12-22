@chapter-matching @domain
Feature: Automatic matching on link
  A match is computed on link from normalised titles, ordinals and document order.

  @wip @TXT-304
  Scenario: Matching by title
    Given audio chapters "Chapter 1" to "Chapter 24" and text chapters "CHAPTER I." to "CHAPTER XXIV."
    When the text is linked
    Then each audio chapter is matched to the text chapter with the same number

  @wip @TXT-304
  Scenario: Matching by order
    Given audio chapters titled "Track 01" to "Track 12" and 12 text chapters with unrelated titles
    When the text is linked
    Then chapters are matched in order and the summary notes that matching used order only

  @wip @TXT-302
  Scenario: Different numbering styles
    Given audio chapter "Chapter Twelve" and text chapter "XII. The Storm"
    When matching runs
    Then they are matched

  @wip @TXT-305
  Scenario: Matching is deterministic
    When matching runs twice on the same inputs
    Then the results are identical
