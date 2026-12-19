# Generated copy of features/unified-search/hostile-and-invalid-plugin-results-screen.feature - do not edit; run tools/bdd/sync-features.sh
@unified-search @widget
Feature: Hostile plugin text on screen
  Plugin-supplied text is drawn as plain text.

  @wip
  Scenario: Markup is shown as text
    Given the Search tab shows a result titled "<b>Free</b> https://evil.example" from "Mock Store"
    Then the row shows the literal text "<b>Free</b> https://evil.example"
    And the text is not bold
    And the row contains no link
