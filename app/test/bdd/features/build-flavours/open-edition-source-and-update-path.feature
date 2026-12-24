# Generated copy of features/build-flavours/open-edition-source-and-update-path.feature - do not edit; run tools/bdd/sync-features.sh
@build-flavours @widget
Feature: Open edition source and update path
  In the open edition, About shows where the app was installed from, when the
  platform reveals it, and how it updates.

  @wip
  Scenario: Android sideload
    Given the open Android app was installed from a downloaded APK
    When the user opens About
    Then About says it was installed directly
    And About says updates are announced in the app and published on the releases page

  @wip
  Scenario: iOS through AltStore
    Given the open iOS app is running
    When the user opens About
    Then About says updates arrive through the AltStore source
    And About shows the source address

  @wip
  Scenario: Installer unknown
    Given the platform does not reveal the installer
    When the user opens About
    Then About omits the installer line
    And About shows the update path
