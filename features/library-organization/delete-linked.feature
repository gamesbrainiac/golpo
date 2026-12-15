@library-organization @domain
Feature: Delete linked books
  Deleting a linked book removes it from the library and releases Golpo's
  access to the file; the user's file is never deleted.

  @wip @LIB-320
  Scenario: Delete a linked book keeps the file
    Given the library holds the book "Dune" linked to the document "dune.m4b" with progress and a bookmark
    When the user deletes the book "Dune" and confirms
    Then the book "Dune" is no longer in the library
    And its progress and bookmark are removed
    And the access to "dune.m4b" is released
    And the document "dune.m4b" still exists

  @wip @LIB-320
  Scenario: Delete a folder with linked and copied books
    Given the library folder "Mixed" holds the copied book "Emma" and the book "Dune" linked to the document "dune.m4b"
    When the user deletes the folder "Mixed" and confirms
    Then the audio file of "Emma" is removed from the device
    And the document "dune.m4b" still exists
