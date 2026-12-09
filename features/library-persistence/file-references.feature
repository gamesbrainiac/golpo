@library-persistence @domain
Feature: File references are relative
  File locations are stored relative to the app storage root so they stay valid
  after app updates and container path changes.

  @wip @LIB-103
  Scenario: Container path changes
    Given books were imported when the app container had one absolute path
    When the app launches after an update that changes that path
    Then all books still resolve to their files

  @wip @LIB-103
  Scenario: Path traversal in stored data
    When a stored relative path contains ".."
    Then it is rejected and treated as a missing file
