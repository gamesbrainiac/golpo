# Generated copy of features/text-reader/reader-states-and-failures.feature - do not edit; run tools/bdd/sync-features.sh
@text-reader @widget
Feature: Reader states and failures
  The Text tab shows distinct states and a failure never interrupts playback.

  @wip
  Scenario: File missing
    Given a playing book whose linked text file was removed from storage
    When the Text tab opens
    Then it shows "Text file missing" with "Download again" or "Add the file again"
    And playback is unaffected

  @wip
  Scenario: Reader crash is contained
    Given a playing book whose text converter throws while opening a chapter
    When the Text tab opens
    Then the Text tab shows "This text could not be opened" with "Retry" and "Unlink"
    And the audio keeps playing
