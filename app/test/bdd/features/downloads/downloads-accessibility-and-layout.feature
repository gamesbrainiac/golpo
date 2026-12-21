# Generated copy of features/downloads/downloads-accessibility-and-layout.feature - do not edit; run tools/bdd/sync-features.sh
@downloads @widget
Feature: Downloads accessibility and layout
  Every row reads as one sentence, announces progress at 25 percent steps and survives large text.

  @wip
  Scenario: Row sentence
    Given a screen reader is on
    And the Downloads tab shows "Dracula" at 42 percent with 12 minutes left
    When a screen reader focuses the active row
    Then it reads "Dracula, downloading, 42 percent, 12 minutes left"

  @wip
  Scenario: Progress is not noisy
    Given a screen reader is on
    And the Downloads tab shows "Dracula" at 24 percent
    When progress passes from 24 percent to 26 percent
    Then exactly one announcement "Dracula, 25 percent" is made

  @wip
  Scenario: Large text
    Given the text scale is 200 percent
    And the Downloads tab shows "Dracula" downloading
    When the Downloads tab is displayed
    Then rows wrap without clipping
    And the pause control stays reachable

  @wip
  Scenario: Progress not colour only
    Given the Downloads tab shows "Dracula" needing attention
    When the Downloads tab is displayed
    Then the entry is marked with an icon and text, not colour alone
