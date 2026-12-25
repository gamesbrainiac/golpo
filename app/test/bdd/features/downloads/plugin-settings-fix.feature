# Generated copy of features/downloads/plugin-settings-fix.feature - do not edit; run tools/bdd/sync-features.sh
@downloads @widget
Feature: Fixes for a plugin without an account
  A plugin that cannot sign in is fixed in its own settings, so its failures offer "Plugin settings".

  Scenario: First download with a bad key
    Given the "LibriVox" book screen is open
    And getDownload of "LibriVox" rejects with "auth-required"
    When the user taps "Download" on the book screen
    Then the book screen shows "Check this plugin's settings"
    And "Plugin settings" opens the "LibriVox" detail screen

  Scenario: Provider cannot prepare the download
    Given the "LibriVox" book screen is open
    And getDownload of "LibriVox" rejects with "not-entitled"
    When the user taps "Download" on the book screen
    Then the book screen shows "LibriVox could not prepare this download. Its activity log says why."
    And the book screen offers "Try again" and "Plugin settings"

  Scenario: Provider cannot be reached
    Given the "LibriVox" book screen is open
    And getDownload of "LibriVox" rejects with "network"
    When the user taps "Download" on the book screen
    Then the book screen shows "LibriVox could not be reached. Try again."
    And the book screen offers "Try again" and "Plugin settings"

  @wip
  Scenario: Recording not available from the plugin
    Given the "LibriVox" book screen is open
    And getDownload of "LibriVox" rejects with "not-entitled" and reason "not-found"
    When the user taps "Download" on the book screen
    Then the book screen shows "This title is not available from LibriVox right now."
    And the book screen offers neither "Plugin settings" nor "Try again"
    And the book screen offers "Download" again

  Scenario: Refresh with a key that was revoked
    Given the Downloads tab shows a "LibriVox" entry whose link needs a refresh
    And getDownload of "LibriVox" rejects with "auth-required"
    When the link of that entry is refreshed
    Then the entry shows "Needs attention: Check this plugin's settings" with the action "Plugin settings"
