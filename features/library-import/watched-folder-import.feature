@library-import @domain
Feature: Import from the watched documents folder
  Audio files placed in the watched folder are imported by the watcher.

  @wip @LIB-214
  Scenario: File dropped while app is closed
    Given the app is not running
    When the file "story.mp3" is copied into the watched folder
    And the app launches
    Then a book titled "story" appears in the library

  @wip @LIB-214
  Scenario: File dropped while app is running
    Given the app is running in the foreground
    When the file "story.mp3" appears in the watched folder
    Then a book titled "story" appears in the library within 5 seconds

  @wip @LIB-214
  Scenario: File still being copied
    Given the app is running in the foreground
    And the file "story.mp3" in the watched folder is still growing
    When the watcher checks the folder
    Then the file "story.mp3" is not imported yet
    When the file "story.mp3" stops growing
    Then a book titled "story" appears in the library

  @wip @LIB-214
  Scenario: Imported source is not re-imported
    Given the file "story.mp3" in the watched folder was imported
    When the app launches again
    Then the file "story.mp3" is no longer in the watched folder or its content hash is remembered
    And the library holds 1 book

  @wip @LIB-214
  Scenario: Android without a chosen folder
    Given the platform is Android
    And no watched folder has been chosen
    When the app launches
    Then no folder is scanned
    And no error is reported
