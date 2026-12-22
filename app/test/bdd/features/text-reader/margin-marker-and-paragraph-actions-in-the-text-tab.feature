# Generated copy of features/text-reader/margin-marker-and-paragraph-actions-in-the-text-tab.feature - do not edit; run tools/bdd/sync-features.sh
@text-reader @widget
Feature: Margin marker and paragraph actions in the Text tab
  The reader reserves a gutter for the "Audio is about here" marker and opens
  paragraph actions on a tap.

  @wip
  Scenario: Gutter at any font size
    Given the Text tab is open
    When the user picks the largest font size and widest margins
    Then the marker gutter remains visible
    And it does not overlap text

  @wip
  Scenario: Tap a paragraph
    Given the Text tab is open on a paragraph that contains no link
    When the user taps the paragraph
    Then an action sheet offers "I'm hearing this" and "Listen from about here" with 44 by 44 point targets
    And the sheet dismisses on tap outside
