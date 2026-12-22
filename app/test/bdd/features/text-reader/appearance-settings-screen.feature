# Generated copy of features/text-reader/appearance-settings-screen.feature - do not edit; run tools/bdd/sync-features.sh
@text-reader @widget
Feature: Appearance settings in the reader
  Appearance changes apply immediately and the reader theme follows the app.

  @wip
  Scenario: Change font size
    Given the Text tab is open with a paragraph at the top of the view
    When the user increases the font size 2 steps
    Then the text reflows immediately
    And the same paragraph stays at the top of the view

  # Needs the player's Text tab (TXT-215). The reader's colour mapping and its
  # 4.5 to 1 contrast in both themes are proved in
  # app/test/features/player/text/appearance_test.dart (TXT-212).
  @wip
  Scenario: Theme follows the app
    Given the Text tab is open in the dark theme
    When the app switches from dark to light
    Then the reader background and text colours switch
    And their contrast is at least 4.5 to 1
