@plugin-host-api @domain
Feature: Import-time metadata enrichment
  Books imported from the device are looked up with the enabled metadata
  plugins after they are saved; only a confident match fills missing details,
  and nothing about the lookup can delay or fail the import.

  @wip @PLG-808
  Scenario: Confident match fills missing details
    Given an enabled metadata plugin whose best candidate is "Dracula" by "Bram Stoker" with a cover and confidence 0.9
    When the untagged file "dracula.mp3" is imported
    And the enrichment queue is idle
    Then the book's author is "Bram Stoker"
    And the book has the candidate's cover
    And the book's title is "dracula"

  @wip @PLG-807
  Scenario: Embedded details are kept
    Given an enabled metadata plugin whose best candidate names the author "B. Stoker" with confidence 0.95
    When a file tagged with the author "Bram Stoker" is imported
    And the enrichment queue is idle
    Then the book's author is "Bram Stoker"

  @wip @PLG-807
  Scenario: Enrichment does not delay the import
    Given an enabled metadata plugin that takes 20 seconds to answer
    When a file tagged with the author "Bram Stoker" is imported
    Then the import finishes before the lookup ends
    And the book is in the library before the lookup ends

  @wip @PLG-807
  Scenario: Failed lookup leaves the book as imported
    Given an enabled metadata plugin whose best candidate names the author "B. Stoker" with confidence 0.95
    And the device is offline
    When a file tagged with the author "Bram Stoker" is imported
    And the enrichment queue is idle
    Then the book's author is "Bram Stoker"
    And no enrichment error is reported
    And no later lookup is queued for that book

  @wip @PLG-807
  Scenario: The user's edit wins over a late match
    Given an enabled metadata plugin whose answer is held back
    And the untagged file "dracula.mp3" is imported
    When the user sets the book's author to "Stoker"
    And the held-back lookup returns "Dracula" by "Bram Stoker" with confidence 0.95
    And the enrichment queue is idle
    Then the book's author is "Stoker"
