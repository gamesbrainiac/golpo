@library-import @domain
Feature: Process very large files in chunks
  Large files are copied in chunks and a full device stops the import cleanly.

  @wip @LIB-204
  Scenario: Memory stays bounded
    Given a file of 3 GB
    When the file is imported
    Then the file is processed in chunks
    And the file is never fully loaded into memory

  @wip @LIB-204
  Scenario: Out of storage mid-copy
    Given a file of 3 GB
    And the device runs out of storage during the copy
    When the file is imported
    Then the import stops
    And no partial copied files remain
    And the import reports that storage is full
