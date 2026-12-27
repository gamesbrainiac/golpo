@plugin-management @widget
Feature: Plugins offered in Settings
  The store edition starts without plugins and offers the ones from Golpo.
  Each is installed one at a time, after the normal consent screen.

  @wip @OSP-202
  Scenario: Offered plugins are listed with what they do
    Given the store edition offers its plugins and none is installed
    When the user opens "Add plugin"
    Then each offered plugin shows its name, a sentence about it and an Install button

  @wip @OSP-202
  Scenario: Offered plugin is accessible
    Given the store edition offers its plugins and none is installed
    And a screen reader is on
    And the system text scale is 200%
    When the user opens "Add plugin"
    Then the entry of the offered plugin "LibriVox" reads its name, its sentence and "Not installed"
    And "Install LibriVox" is a button with a target of at least 48 points
    And no text of the offered plugins is cut off

  @wip @OSP-202
  Scenario: Installing an offered plugin asks first
    Given the store edition offers its plugins and none is installed
    When the user opens "Add plugin"
    And the user taps Install on the offered plugin "LibriVox"
    Then the consent screen shows the badge "Golpo" and what "LibriVox" can access
    And the consent screen has no unverified warning
    And no offered plugin is installed

  @wip @OSP-202
  Scenario: Offered plugin installs offline
    Given the store edition offers its plugins and none is installed
    And the device is offline
    When the user opens "Add plugin"
    And the user taps Install on the offered plugin "LibriVox"
    And the user accepts the consent screen
    Then the offered plugin "LibriVox" is installed and enabled
    And the entry of the offered plugin "LibriVox" shows "Installed"

  @wip @OSP-202
  Scenario: Declining an offered plugin
    Given the store edition offers its plugins and none is installed
    When the user opens "Add plugin"
    And the user taps Install on the offered plugin "LibriVox"
    And the user cancels the consent screen
    Then no offered plugin is installed
    And the entry of the offered plugin "LibriVox" shows the Install button

  @wip @OSP-202
  Scenario: Offered plugin is damaged
    Given the store edition offers its plugins and none is installed
    And the package of the offered plugin "LibriVox" is damaged
    When the user opens "Add plugin"
    And the user taps Install on the offered plugin "LibriVox"
    Then the screen says that the offered plugin "LibriVox" could not be installed
    And the offered plugin "Open Library" can still be installed
