@downloads @domain
Feature: Hand-off to the library
  A finished book is handed to the library once, with its source recorded.

  @wip @SRD-314
  Scenario: Successful hand-off
    Given a download manager with a fake transfer engine
    And a fake import service
    When the last file of a book is verified
    Then addCompletedDownload is called once with the files in order, chapter titles and the source recorded
    And the entry moves to Finished

  @wip @SRD-314
  Scenario: Source is recorded
    Given a download manager with a fake transfer engine
    And a fake import service
    And a book was handed off from the plugin "Mock Store"
    When the book appears in the library
    Then its source shows the plugin name "Mock Store"
    And a search for the same title shows "In your library"

  @wip @SRD-314
  Scenario: Hand-off fails
    Given a download manager with a fake transfer engine
    And a fake import service that rejects the import
    When the last file of a book is verified
    Then the files are kept
    And the entry shows "Needs attention: Could not add to library"
    And Retry calls the import entry point again

  @wip @SRD-314
  Scenario: Exactly once
    Given a download manager with a fake transfer engine
    And a fake import service
    And the app restarts between the last file finishing and hand-off confirmation
    When the app launches again
    Then hand-off is re-run once
    And the library holds one copy

  @wip @SRD-314
  Scenario: Metadata gaps
    Given a download manager with a fake transfer engine
    And a fake import service
    And a descriptor without chapters
    When the last file of a book is verified
    Then the book is handed off with files only
    And the library derives chapters itself
