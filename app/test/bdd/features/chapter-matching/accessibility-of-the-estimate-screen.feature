# Generated copy of features/chapter-matching/accessibility-of-the-estimate-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Accessibility of the estimate
  Screen reader users jump to the estimate by action; scaling never changes it.

  @wip
  Scenario: Jump by action
    Given a screen reader is focused on the Text tab and the audio advances
    When the estimate moves
    Then focus does not move and the "Estimated position" toggle action moves focus to the estimated paragraph

  @wip
  Scenario: Paragraph actions by screen reader
    When a screen reader focuses a paragraph
    Then "I'm hearing this" and "Listen from about here" are available as custom actions

  @wip
  Scenario: Text scaling
    Given the estimated paragraph is paragraph 35
    When system text size changes to 200 percent
    Then the estimate is still paragraph 35 and it is brought into view
