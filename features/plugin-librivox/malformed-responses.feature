@plugin-librivox @tooling
Feature: Empty and malformed catalogue responses
  The catalogue's "not found" answer is an empty result, bad records are
  dropped one by one, and an unparseable answer is a plugin fault.

  @wip @REF-204
  Scenario: No matches
    Given the LibriVox plugin is loaded on the harness
    When the catalogue answers that no audiobooks were found
    Then search resolves with an empty items list and no nextPage

  @wip @REF-204
  Scenario: One malformed record
    Given the LibriVox plugin is loaded on the harness
    When one of ten records lacks a title
    Then nine items are returned and the drop is logged

  @wip @REF-205
  Scenario: Response is not JSON
    Given the LibriVox plugin is loaded on the harness
    When the catalogue returns an HTML error page with status 200
    Then the plugin rejects with "plugin-fault" reason "bad-response"
