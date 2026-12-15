@plugin-librivox @tooling
Feature: Empty and malformed catalogue responses
  The catalogue's "not found" answer is an empty result, bad records are
  dropped one by one, and an unparseable answer is a network error.

  Scenario: No matches
    Given the LibriVox plugin is loaded on the harness
    When the catalogue answers that no audiobooks were found
    Then search resolves with an empty items list and no nextPage

  Scenario: One malformed record
    Given the LibriVox plugin is loaded on the harness
    When one of ten records lacks a title
    Then nine items are returned and the drop is logged

  Scenario: Response is not JSON
    Given the LibriVox plugin is loaded on the harness
    When the catalogue returns an HTML error page with status 200
    Then the plugin rejects with "network" and no reason
