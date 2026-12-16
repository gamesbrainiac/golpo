# Generated copy of features/library-import/import-progress.feature - do not edit; run tools/bdd/sync-features.sh
@library-import @widget
Feature: Show import progress
  A progress indicator shows how far an import has come and lets the user cancel.

  Scenario: Progress for a large import
    Given the app is running
    When a batch of 5 files is importing
    Then the progress indicator shows "chapter-3.mp3"
    And the progress indicator shows "2 of 5"

  Scenario: Progress is accessible
    Given the app is running
    And a batch of 5 files is importing
    When a screen reader focuses the progress indicator
    Then the screen reader announces "40 percent complete"
    And the "Cancel" button tap target is at least 44 points

  Scenario: App sent to background
    Given the app is running
    And a batch of 5 files is importing
    And 2 of the 5 files have finished importing
    When the app is left
    And the app opens
    Then the import continues
    And the 2 finished files are not imported again

  Scenario: Progress for a linked import
    Given the app is running
    When a batch of 5 linked files is being added
    Then the progress indicator shows "chapter-3.mp3"
    And the progress indicator shows "2 of 5"
    And the progress indicator shows no copying step

  Scenario: Progress is shown as soon as the picker closes
    Given the app is running
    When 2 files are picked and their access grants are still being checked
    Then the import sheet shows "Getting ready"
    And a screen reader announces "Getting ready to import"
    And cancelling releases the grants already taken
