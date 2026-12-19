@companion-texts @domain
Feature: Storage accounting
  Text files and their converted caches count in storage usage as a separate
  Companion text line, and free space is checked before linking.

  @wip @TXT-110
  Scenario: Per-book usage
    Given the library holds the book "Dracula" with 300 MB of audio and a linked text of 2 MB
    When the user opens the storage view of "Dracula"
    Then it shows an audio line of 300 MB and a "Companion text" line of 2 MB separately

  @wip @TXT-110
  Scenario: Not enough space
    Given the library contains the book "Dracula"
    And the free space is 1 MB
    When the user links a valid text of 2 MB to "Dracula"
    Then linking is refused with the amount needed
    And nothing is stored
