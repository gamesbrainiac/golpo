# Generated copy of features/text-reader/cover-and-text-switch-in-the-player.feature - do not edit; run tools/bdd/sync-features.sh
@text-reader @widget
Feature: Cover and Text switch in the player
  A book with a linked text shows a Cover / Text switch in the player header; the
  reader replaces the cover while the controls stay usable.

  @wip
  Scenario: Switch appears with a text
    Given a book with a linked text
    When the player opens
    Then the header shows a Cover / Text switch with Cover selected

  @wip
  Scenario: Text keeps controls visible
    Given a playing book with a linked text
    When the user selects Text
    Then the reader replaces the cover
    And the scrubber, transport and control row stay visible
    And playback is unaffected

  @wip
  Scenario: No text, no switch
    Given a book without a linked text
    When the player opens
    Then no Cover / Text switch is shown

  @wip
  Scenario: Switch is remembered per book
    Given a book with a linked text and the user left the player on Text
    When the same book's player is reopened
    Then the Text tab is selected
