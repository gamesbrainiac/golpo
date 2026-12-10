@plugin-host-api @domain
Feature: Metadata contract
  lookupMetadata returns at most 10 candidates, each with a confidence.

  @wip @PLG-414
  Scenario: Candidates returned
    Given a plugin whose metadata lookup returns 4 candidates
    When the host looks up metadata for "Dracula" by "Bram Stoker"
    Then the host receives up to 10 candidates ordered by confidence

  @wip @PLG-414
  Scenario: Too many candidates
    Given a plugin whose metadata lookup returns 50 candidates
    When the host looks up metadata for "Dracula" by "Bram Stoker"
    Then the host keeps the first 10 candidates
    And the truncation is logged to the plugin log
