@library-persistence @domain
Feature: Recover from missing files
  Books whose files are missing on disk are detected without blocking launch.
  The list row states and recovery actions are in missing-files-ui.feature.

  @wip @LIB-109
  Scenario: Some parts missing
    When one part of a multi-file book is missing
    Then the book is flagged partial and available parts remain listed

  @wip @LIB-109
  Scenario: Check does not block launch
    When the library holds many books
    Then the missing-file check runs in the background and the list appears immediately
