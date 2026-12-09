# Generated copy of features/player-ui/text-scaling-and-small-screens.feature - do not edit; run tools/bdd/sync-features.sh
@player-ui @widget
Feature: Text scaling and small screens
  The player stays usable at 200 percent text and on 320 point wide screens.

  @wip
  Scenario: Large text
    Given the system text size is 200 percent
    When the player is opened
    Then no text is clipped and the transport controls remain reachable

  @wip
  Scenario: Small screen
    Given a 320 by 568 point screen
    When the player is opened
    Then cover art shrinks so that all controls fit
