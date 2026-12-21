@downloads @domain
Feature: Partial data cleanup
  Part files, temporary files and keys are removed on cancel and at launch, and library files are never touched.

  @wip @SRD-312
  Scenario: Cancel removes everything
    Given a download manager with a fake transfer engine
    And a half-finished book with part files, temporary files and keys
    When the user cancels it
    Then its part files, temporary files and keys are deleted

  @wip @SRD-312
  Scenario: Orphans are swept
    Given a download manager with a fake transfer engine
    And a part file has no entry
    When the app starts
    Then the part file is deleted

  @wip @SRD-312
  Scenario: Library files are safe
    Given a download manager with a fake transfer engine
    And the library storage root holds files
    When cleanup runs
    Then no file under the library storage root is removed

  @wip @SRD-312
  Scenario: Cleanup failure is tolerated
    Given a download manager with a fake transfer engine
    And a part file cannot be deleted
    When the entry is removed
    Then the entry is still removed
    And the part file is retried at next launch
