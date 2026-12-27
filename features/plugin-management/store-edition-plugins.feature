@plugin-management @domain
Feature: Plugins of the store edition
  The store edition starts without a plugin and only offers the bundled
  first-party ones. What the user installed, changed or removed is kept over
  an app update, and nothing is installed that was not there before.

  Scenario: First launch of the store edition installs no plugin
    Given a fresh installation of the store edition
    When the store edition launches
    Then the store edition has no plugin installed
    And no plugin code runs and no request is made for a plugin

  Scenario: Offered package that is not from Golpo
    Given an offered entry whose package is not signed by the first-party key
    When the user installs that offered entry
    Then the offered install is refused before the consent screen
    And nothing of the offered package is stored

  Scenario: Removed offered plugin is offered again
    Given a store installation with LibriVox installed
    When the user removes LibriVox and restarts the store edition
    Then LibriVox is offered and not installed

  Scenario: Offered plugin installed again
    Given a store installation from which the user removed LibriVox
    When the user installs LibriVox from the offered plugins
    Then the consent screen was shown for LibriVox
    And LibriVox starts with its default settings and no stored key

  Scenario: Installed plugins survive the store update
    Given a store installation with LibriVox installed and "Download from" set to TorBox
    When the store edition is updated and launched
    Then LibriVox is still installed and enabled with the same settings and stored key

  Scenario: Store update installs nothing new
    Given a store installation from which the user removed Open Library
    When the store edition is updated and launched
    Then Open Library is offered and not installed
    And a plugin that is new in the update is offered and not installed

  @wip @OSP-205
  Scenario: Restore into a store edition without plugins
    Given a backup made in an installation with plugins
    And a fresh installation of the store edition
    When the backup is imported into the store edition
    Then the books, progress and bookmarks of the backup appear
    And the store edition has no plugin installed
