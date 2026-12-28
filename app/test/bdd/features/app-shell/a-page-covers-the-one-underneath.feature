# Generated copy of features/app-shell/a-page-covers-the-one-underneath.feature - do not edit; run tools/bdd/sync-features.sh
@app-shell @widget
Feature: A page covers the one underneath
  One rule in the router covers every page that opens inside a tab.

  Scenario: Opening a page on iPhone
    Given an iPhone with the Settings tab open
    When the playback settings page is halfway in
    Then nothing of the page underneath is visible through it
