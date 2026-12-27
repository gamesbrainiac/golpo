@locate-by-listening @domain
Feature: Life of automatic points
  They can be found again, so they go sooner than the listener's own.

  @wip @LOC-502
  Scenario: Automatic points survive a restart
    Given a place was found by listening
    When Golpo is closed and opened again
    Then the estimate still uses it

  @wip @LOC-501
  Scenario: Not in a backup
    When a backup is made and restored
    Then the listener's own points are there and the automatic ones are not

  @wip @LOC-501
  Scenario: Match of the chapter changes
    Given chapters 3 and 5 have automatic points
    When the match of chapter 5 changes
    Then the automatic points of chapter 5 are gone and those of chapter 3 stay

  @wip @LOC-501
  Scenario: Unlinking the text
    When the text is unlinked and its file is kept
    Then the automatic points are gone and the listener's own points are kept for a new link
