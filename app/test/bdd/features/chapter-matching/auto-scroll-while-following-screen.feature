# Generated copy of features/chapter-matching/auto-scroll-while-following-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Auto-scroll while following
  Auto-scroll works in portrait and landscape, and in long paragraphs.

  Scenario: Landscape
    Given the Text tab is following in landscape
    When the audio advances
    Then auto-scroll behaves as in portrait

  Scenario: Paragraph longer than the page
    Given the reader is following in a paragraph that is longer than the page
    When the audio is read through that paragraph
    Then the estimated place stays on the page
