@playback-engine @domain
Feature: Volume boost
  Android offers a volume boost setting that raises output above the normal
  maximum for quiet recordings and applies to all books. iOS has no boost and
  does not show the setting.

  Scenario: Enable boost
    Given boost is off
    When the user turns boost on
    Then output gain increases for the current and later books

  Scenario: No boost on iOS
    Given the app runs on iOS
    When the playback settings are opened
    Then no volume boost setting is shown

  Scenario: Boost persists
    Given boost is on
    When the app is restarted
    And the user taps play
    Then boost is still on
