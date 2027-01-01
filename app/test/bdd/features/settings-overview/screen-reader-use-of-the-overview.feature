# Generated copy of features/settings-overview/screen-reader-use-of-the-overview.feature - do not edit; run tools/bdd/sync-features.sh
@settings-overview @widget
Feature: Screen reader use of the overview
  Mirrors the requirement "Screen reader use of the overview" of the settings-overview spec.

  @wip
  Scenario: A row is read as one button
    When a screen reader reaches the Downloads row
    Then it says the name and the state as one button, and nothing about the icon
