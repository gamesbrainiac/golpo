# Generated copy of features/player-ui/full-screen-player.feature - do not edit; run tools/bdd/sync-features.sh
@player-ui @widget
Feature: Full-screen player layout
  The full-screen player shows the cover, titles, scrubber, transport controls and the four-control row.

  @wip
  Scenario: Open the player
    Given a book is loaded
    When the user opens the full-screen player
    Then all listed elements are visible with the current book data

  @wip
  Scenario: Skip labels reflect settings
    Given skip back is 15 seconds and skip forward is 30 seconds
    When the player is shown
    Then the skip buttons show 15 and 30

  @wip
  Scenario: Output control shows an icon
    Given audio plays on the phone speaker
    When the player is shown
    Then the output control shows the phone icon and not the word "Phone" alone

  @wip
  Scenario: Cover missing
    Given a book without a cover
    When the player is shown
    Then a placeholder cover with the book title initial is drawn
