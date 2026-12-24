# Generated copy of features/open-distribution-android/in-app-update-check.feature - do not edit; run tools/bdd/sync-features.sh
@open-distribution-android @widget
Feature: In-app update check
  The open Android app looks for a newer stable release at most daily and on request.

  @wip
  Scenario: New version exists
    When the latest release is newer than the installed version
    Then the app shows "Version 1.5.0 is available" with the notes and a Download button

  @wip
  Scenario: Already current
    When the installed version equals the latest
    Then the app shows "You have the latest version" after a manual check and nothing otherwise

  @wip
  Scenario: Rate limit or offline
    When the lookup fails because the device is offline or the service limits requests
    Then the app says the check could not be done right now and tries again no sooner than the next day unless the user retries

  @wip
  Scenario: No stable release yet
    When the releases repository has no stable release
    Then the app shows no banner and a manual check says "You have the latest version"

  @wip
  Scenario: Checks at most daily
    When the app starts twice within 24 hours
    Then only the first start makes a request
