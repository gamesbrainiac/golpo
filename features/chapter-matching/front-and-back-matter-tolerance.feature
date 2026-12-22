@chapter-matching @domain
Feature: Front and back matter tolerance
  Front and back matter and credits are left out of the order alignment.

  @wip @TXT-304
  Scenario: Gutenberg licence ignored
    Given a Gutenberg text with a header, 27 chapters and a licence section, and an audiobook with 27 chapters plus "Opening Credits"
    When matching runs
    Then the 27 audio chapters match the 27 text chapters and the opening credits and licence stay unmatched

  @wip @TXT-304
  Scenario: Preface present in both
    Given the audiobook has a chapter "Preface" and the text has a chapter "Preface"
    When matching runs
    Then those two are matched by title
