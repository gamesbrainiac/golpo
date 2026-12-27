# Generated copy of features/locate-by-listening/another-chapter-is-only-suggested-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: Another chapter is only suggested
  No chapter match changes without the listener's yes.

  @wip
  Scenario: Found in the next chapter
    Given audio chapter 6 is matched to text chapter 6
    When listening finds the words in text chapter 7
    Then a line says that this sounds like chapter 7, and no match has changed

  @wip
  Scenario: Suggestion accepted
    Given the line suggests text chapter 7 for audio chapter 6
    When the listener chooses "Match this chapter"
    Then audio chapter 6 is matched to text chapter 7 as a correction by the listener, with Undo

  @wip
  Scenario: Suggestion refused
    When the listener chooses "Not now"
    Then the line goes away and does not come back for this chapter while the player stays open
