@chapter-matching @widget
Feature: Correction points ("I'm hearing this")
  Paragraph actions open on a tap.

  @wip @TXT-322
  Scenario: Paragraph actions need no long-press
    When the user taps a paragraph
    Then the paragraph actions open without a long-press and text selection and link taps still work
