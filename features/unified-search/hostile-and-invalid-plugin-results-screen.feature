@unified-search @widget
Feature: Hostile plugin text on screen
  Plugin-supplied text is drawn as plain text.

  @wip @SRD-111
  Scenario: Markup is shown as text
    Given the Search tab shows a result titled "<b>Free</b> https://evil.example" from "Mock Store"
    Then the row shows the literal text "<b>Free</b> https://evil.example"
    And the text is not bold
    And the row contains no link
