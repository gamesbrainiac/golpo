@text-reader @widget
Feature: Landscape and tablet layout
  The Text tab adapts to landscape phones and tablets without losing the reading
  position or interrupting playback.

  @wip @TXT-217
  Scenario: Rotate on a phone
    Given the Text tab is open in portrait while a book plays
    When the device rotates to landscape
    Then the text sits beside the controls
    And the same paragraph stays in view
    And playback is not interrupted

  @wip @TXT-217
  Scenario: Tablet column
    Given a 12-inch tablet
    When the Text tab opens
    Then the text column does not exceed 70 characters
    And the column is centred
