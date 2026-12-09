@library-persistence @domain
Feature: Settings survive restart and upgrade
  Sort, filter, theme and library preferences persist across restarts and
  upgrades.

  @wip @LIB-106
  Scenario: Setting persists
    When the user changes the theme and relaunches
    Then the theme is retained

  @wip @LIB-118
  Scenario: Theme chosen before this version
    Given the user chose the theme mode with the app shell setting before the settings store existed
    When the app first starts with the settings store
    Then the same theme mode is kept and stored in the settings store

  @wip @LIB-106
  Scenario: Unknown setting after downgrade
    When the store contains a setting key the app does not know
    Then it is ignored and kept intact
