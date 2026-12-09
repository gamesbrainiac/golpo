# Generated copy of features/app-shell/sample-widget.feature - do not edit; run tools/bdd/sync-features.sh
# PIPELINE SAMPLE (task FND-203): proves the @widget pipeline end to end.
# Delete this file, and its generated copy, when task 4.1 lands the real app-shell features.
@app-shell @widget
Feature: Pipeline sample widget feature
  Scenario: Sample app shows its prompt text
    Given the app is running
    Then I see "You have pushed the button this many times:" text
