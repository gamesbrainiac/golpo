@chapter-matching @widget
Feature: Correction points ("I'm hearing this")
  Paragraph actions open on a tap.

  Scenario: Paragraph actions need no long-press
    When the user taps a paragraph
    Then the paragraph actions open without a long-press and text selection and link taps still work
