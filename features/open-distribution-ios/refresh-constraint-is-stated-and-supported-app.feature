@open-distribution-ios @widget
Feature: Refresh constraint is stated and supported
  Mirrors the requirement "Refresh constraint is stated and supported" of the open-distribution-ios spec.

  Scenario: About shows the note
    When the user opens About in the open iOS app
    Then it shows a short note that AltStore must refresh the app regularly
