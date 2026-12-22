# Generated copy of features/text-reader/landscape-and-tablet-layout.feature - do not edit; run tools/bdd/sync-features.sh
@text-reader @widget
Feature: Landscape and tablet layout
  The Text tab adapts to landscape phones and tablets without losing the reading
  position or interrupting playback.

  @wip
  Scenario: Rotate on a phone
    Given the Text tab is open in portrait while a book plays
    When the device rotates to landscape
    Then the text sits beside the controls
    And the same paragraph stays in view
    And playback is not interrupted

  @wip
  Scenario: Tablet column
    Given a 12-inch tablet
    When the Text tab opens
    Then the text column does not exceed 70 characters
    And the column is centred
