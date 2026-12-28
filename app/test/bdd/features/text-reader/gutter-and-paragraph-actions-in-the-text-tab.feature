# Generated copy of features/text-reader/gutter-and-paragraph-actions-in-the-text-tab.feature - do not edit; run tools/bdd/sync-features.sh
@text-reader @widget
Feature: Gutter and paragraph actions in the Text tab
  The reader keeps an empty gutter at the start of the text and opens
  paragraph actions on a tap.

  Scenario: Gutter at any font size
    Given the Text tab is open
    When the user picks the largest font size and widest margins
    Then the empty gutter keeps its width
    And it does not overlap text

  Scenario: Tap a paragraph
    Given the Text tab is open on a paragraph that contains no link
    When the user taps the paragraph
    Then an action sheet offers "I'm hearing this" and "Listen from about here" with 44 by 44 point targets
    And the sheet dismisses on tap outside
