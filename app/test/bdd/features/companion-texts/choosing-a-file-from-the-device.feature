# Generated copy of features/companion-texts/choosing-a-file-from-the-device.feature - do not edit; run tools/bdd/sync-features.sh
@companion-texts @widget
Feature: Choosing a file from the device
  Add a file and Choose a file copy a picked EPUB, MOBI or TXT into app storage,
  validate it and link it, and never touch the original.

  @wip
  Scenario: Pick a valid EPUB
    Given the book detail screen of the library book "Dracula" has no linked text
    When the user picks a valid EPUB of "2 MB" with the system picker
    Then the file is copied and validated and linked
    And the card shows the title "Dracula" and the size "2 MB"

  @wip
  Scenario: Cancel the picker
    Given the book detail screen of the library book "Dracula" has no linked text
    When the user dismisses the system picker
    Then nothing is copied
    And the screen is unchanged

  @wip
  Scenario: Unsupported file chosen
    Given the book detail screen of the library book "Dracula" has no linked text
    When the user picks a PDF with the system picker
    Then the screen shows "Golpo can link EPUB, MOBI and TXT files"
    And nothing is linked
