# Generated copy of features/chapter-matching/leaving-follow-mode-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Leaving follow mode
  Scrolling or navigating by hand stops following until the user turns it back on.

  @wip
  Scenario: Navigate to another chapter
    When the user picks chapter 10 in the text contents while audio is in chapter 4
    Then the reader shows chapter 10 and the "Estimated position" indicator is shown as off
