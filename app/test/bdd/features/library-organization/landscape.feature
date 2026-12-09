# Generated copy of features/library-organization/landscape.feature - do not edit; run tools/bdd/sync-features.sh
@library-organization @widget
Feature: Landscape layouts
  The Library tab and its dialogs work in portrait and landscape without losing state.

  @wip
  Scenario: Rotate the library
    Given the library shows the folder "Sci-fi" with the rows of "Dune" and "Emma" selected
    When the device is rotated to "landscape"
    Then the list uses columns beside the navigation rail
    And the selection and scroll position are kept

  @wip
  Scenario: Dialogs in landscape
    Given the device is rotated to "landscape"
    And the system text scale is 200%
    When the duplicate dialog opens
    Then the dialog content scrolls
    And the dialog buttons stay reachable
