@companion-texts @domain
Feature: Library backup includes links
  The backup keeps each link and its corrections but never the text file, and a
  restore asks for the missing file again.

  @wip @TXT-111
  Scenario: Export includes links
    Given a library with 3 linked texts
    When the user exports a backup
    Then the backup lists 3 links
    And the backup contains no text file bytes

  @wip @TXT-111
  Scenario: Restore with plugin source
    Given a backup of the book "Dracula" linked to the text "g345" of the plugin "Project Gutenberg" with manual chapter corrections
    And the plugin "Project Gutenberg" is installed on a new device
    When the backup is restored
    Then the companion card state of "Dracula" is "Text file missing" with the action "Download again"
    When the user chooses "Download again"
    Then the text is restored with the saved corrections

  @wip @TXT-111
  Scenario: Restore with device file
    Given a backup of the book "Dracula" linked to a text whose source was a local file
    When the backup is restored
    Then the companion card state of "Dracula" is "Text file missing" with the action "Add the file again"
    And a file whose hash matches is accepted
    And a file with a different hash asks for confirmation
