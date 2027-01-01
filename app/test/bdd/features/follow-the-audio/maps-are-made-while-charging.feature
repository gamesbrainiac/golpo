# Generated copy of features/follow-the-audio/maps-are-made-while-charging.feature - do not edit; run tools/bdd/sync-features.sh
@follow-the-audio @widget
Feature: Maps are made while charging
  Mirrors the requirement "Maps are made while charging" of the follow-the-audio spec.

  @wip
  Scenario: The charger is pulled out
    When the charger is pulled out while Golpo makes a map by itself
    Then the work stops and goes on at the same place when the device charges again

  @wip
  Scenario: The app is closed in the middle
    When the app is closed while a map is made and opened again
    Then at most one minute of the work is done again

  @wip
  Scenario: A book that is not complete waits
    When some files of a book are not on the device yet
    Then no map is made for the missing files and nothing is downloaded for it
