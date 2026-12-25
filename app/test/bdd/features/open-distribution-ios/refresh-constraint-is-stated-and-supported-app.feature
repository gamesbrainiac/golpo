# Generated copy of features/open-distribution-ios/refresh-constraint-is-stated-and-supported-app.feature - do not edit; run tools/bdd/sync-features.sh
@open-distribution-ios @widget
Feature: Refresh constraint is stated and supported
  Mirrors the requirement "Refresh constraint is stated and supported" of the open-distribution-ios spec.

  @wip
  Scenario: About shows the note
    When the user opens About in the open iOS app
    Then it shows a short note that AltStore must refresh the app regularly
