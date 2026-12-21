@downloads @domain
Feature: Play while downloading
  The book source reports per-file completeness so playback can start early.

  @wip @SRD-315
  Scenario: Reaching an unfinished file
    Given a download book source with file 1 of 12 complete
    And the player is playing file 1
    When playback reaches the end of the last complete file
    Then the player waits
    And the player resumes automatically when the next file completes

  @wip @SRD-315
  Scenario: Pause or cancel while playing
    Given a download book source with file 1 of 12 complete
    And the player is playing file 1
    When the user cancels the download while listening
    Then playback of completed files continues until they end
    And playback then stops with "Download cancelled"

  @wip @SRD-315
  Scenario: Seamless library switch
    Given a download book source with file 1 of 12 complete
    And the player is playing file 1
    When the download completes during playback
    Then playback continues at the same position from the library copy
