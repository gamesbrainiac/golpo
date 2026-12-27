# Generated copy of features/plugin-management/plugin-report.feature - do not edit; run tools/bdd/sync-features.sh
@plugin-management @widget
Feature: Reporting a problem with a plugin
  The detail screen opens Golpo's public issues page with the plugin's name
  and version filled in. The app itself sends nothing.

  @wip
  Scenario: Report opens the issues page
    Given the plugin "Example Books" with version "1.2.0" is installed
    When the user taps the report button of "Example Books"
    And the user agrees to open the report address
    Then the system browser opens a new issue at "https://github.com/gamesbrainiac/golpo/issues/new" that names "Example Books" and "1.2.0"

  @wip
  Scenario: Report holds nothing about the person
    Given the signed-in plugin "Example Books" has a stored key and changed settings
    When the user taps the report button of "Example Books"
    Then the report address holds the name "Example Books", the version "1.2.0" and fixed text, and nothing else

  @wip
  Scenario: Cancelling a report
    Given the plugin "Example Books" with version "1.2.0" is installed
    When the user taps the report button of "Example Books"
    And the user cancels where the report address is shown
    Then no browser is opened and nothing is requested

  @wip
  Scenario: Hostile plugin name in a report
    Given a plugin whose name holds "&body=", a line break, a backtick, "@someone" and a direction-changing character
    When the user taps the report button of the plugin with the hostile name
    Then the report address has only the parameters "title" and "body"
    And the hostile name appears in it as plain text of at most 40 characters that mentions nobody

  @wip
  Scenario: No browser for a report
    Given the plugin "Example Books" with version "1.2.0" is installed
    And the device cannot open an address
    When the user taps the report button of "Example Books"
    And the user agrees to open the report address
    Then the screen says "GitHub could not be opened" and shows "https://github.com/gamesbrainiac/golpo/issues/new" as text that can be copied

  @wip
  Scenario: Report button is accessible
    Given a screen reader is on
    And the system text scale is 200%
    When a screen reader traverses the detail screen of "Example Books"
    Then "Report a problem with this plugin, opens GitHub in your browser" is announced as a button with a 44 pt target
