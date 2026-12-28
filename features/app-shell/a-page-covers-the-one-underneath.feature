@app-shell @widget
Feature: A page covers the one underneath
  One rule in the router covers every page that opens inside a tab.

  Scenario: Opening a page on iPhone
    Given an iPhone with the Settings tab open
    When the playback settings page is halfway in
    Then nothing of the page underneath is visible through it
