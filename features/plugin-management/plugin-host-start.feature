@plugin-management @domain
Feature: Plugin host in the app
  The app starts the plugin host after the library is open, seeds the bundled
  plugins once, keeps what the user removed removed, keeps credit suspensions
  across restarts and never loads development-signed plugins in a release.

  @wip @PLG-804
  Scenario: Removed built-in plugin stays removed after a restart
    Given the plugin host has seeded the bundled plugins
    And the user removes a seeded bundled plugin
    When the plugin host starts again
    Then that bundled plugin is not installed again
    And the built-in plugin entries list it as removed by the user

  @wip @PLG-804
  Scenario: Development-signed plugins are not loaded in release builds
    Given a release build whose bundled plugins are signed with the development key
    When the plugin host starts
    Then no plugin is installed or loaded
    And the plugin host is unavailable with the reason "Built-in plugins are not signed for release"

  @wip @PLG-802
  Scenario: Credit suspension survives a restart
    Given a plugin suspended after an unexplained credit drop
    When the plugin host starts again
    Then the plugin is still suspended with the same reason
    And the plugin runs again only after the user re-enables it
