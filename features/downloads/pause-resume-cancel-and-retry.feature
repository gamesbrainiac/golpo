@downloads @domain
Feature: Pause, resume, cancel and retry
  Each entry can be paused, resumed, cancelled after confirmation and retried from its last verified file.

  @wip @SRD-305
  Scenario: Pause keeps progress
    Given a download manager with a fake transfer engine
    And the download of "Dracula" is at 40 percent
    When the user pauses the download of "Dracula"
    Then transfer stops
    And the entry shows "Paused" at 40 percent with the action "Resume"

  @wip @SRD-305
  Scenario: Resume continues
    Given a download manager with a fake transfer engine
    And the download of "Dracula" is paused at a saved offset of 40 MB
    When the user resumes the download of "Dracula"
    Then it continues from the saved offset, not from zero

  @wip @SRD-305
  Scenario: Cancel asks first
    Given a download manager with a fake transfer engine
    And the download of "Dracula" is at 40 percent
    When the user taps "Cancel download" on "Dracula"
    Then a confirmation names "Dracula"
    And data is deleted only after the user confirms

  @wip @SRD-305
  Scenario: Retry after failure
    Given a download manager with a fake transfer engine
    And a failed entry whose first 3 files are verified
    When the entry is retried
    Then only file 4 onward is transferred
