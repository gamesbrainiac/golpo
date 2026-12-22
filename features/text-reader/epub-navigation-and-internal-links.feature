@text-reader @domain
Feature: EPUB navigation and internal links
  The text table of contents comes from the navigation document or NCX with a spine
  fallback; internal links resolve to anchors inside the book.

  @wip @TXT-203
  Scenario: Table of contents from navigation document
    Given an EPUB whose navigation document has 24 entries
    When the EPUB is converted
    Then the contents list has those 24 entries in order

  @wip @TXT-206
  Scenario: Broken internal link
    Given an EPUB with a link to a missing anchor
    When the link is resolved
    Then it resolves to no target
    And no error is reported
