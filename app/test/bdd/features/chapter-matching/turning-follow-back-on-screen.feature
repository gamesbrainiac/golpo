# Generated copy of features/chapter-matching/turning-follow-back-on-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Turning follow back on
  The estimated position indicator is a toggle that resumes following.

  @wip
  Scenario: Tap the indicator
    Given the reader is in text chapter 10, not following, and audio is in chapter 4
    When the user taps "Estimated position"
    Then the reader shows text chapter 4 at the estimated paragraph and the indicator is shown as on

  @wip
  Scenario: Tap the indicator while following
    Given the reader is following
    When the user taps "Estimated position"
    Then following turns off and the text stays where it is

  @wip
  Scenario: Audio chapter without text
    Given audio is in "Opening credits" with no match
    When the reader is open
    Then the indicator is disabled with the explanatory label
