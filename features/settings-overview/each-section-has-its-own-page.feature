@settings-overview @widget
Feature: Each section has its own page
  Mirrors the requirement "Each section has its own page" of the settings-overview spec.

  @wip @SET-101
  Scenario: Open a section and go back
    When the listener scrolls down, opens Backup and goes back
    Then the overview stands where it was

  @wip @SET-101
  Scenario: A link opens the section's page
    When the listener taps "Open AI summaries" in the Recap tab
    Then the AI summaries page is open and going back from there does not skip the overview
