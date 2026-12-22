@text-reader @domain
Feature: Reading position is saved per book
  The reading position (chapter, paragraph, offset) is stored per audiobook and
  survives restarts.

  @wip @TXT-211
  Scenario: Restore after restart
    Given the user read to paragraph 40 of chapter 6 and force-quit the app
    When the Text tab is reopened
    Then the reader shows paragraph 40 of chapter 6 at the top

  @wip @TXT-211
  Scenario: Positions are per book
    Given two books that each have a saved reading position
    When each book's reading position is restored
    Then each restores its own

  @wip @TXT-211
  Scenario: Position after replacing the text
    Given a book whose link is replaced by another text
    When the new link is saved
    Then the reading position is the estimated paragraph of the matching chapter of the audio position
    And it is the beginning when there is no estimate
