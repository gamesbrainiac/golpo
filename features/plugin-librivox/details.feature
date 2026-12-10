@plugin-librivox @tooling
Feature: LibriVox details
  getDetails returns the search fields plus a plain-text description, the
  language, the release date and one chapter per section.

  @wip @REF-206
  Scenario: Details with chapters
    Given the LibriVox plugin is loaded on the harness
    When the host requests details for a recording with 12 sections
    Then it receives 12 chapters with titles and durations and the plain-text description

  @wip @REF-206
  Scenario: Unknown recording
    Given the LibriVox plugin is loaded on the harness
    When the id no longer exists in the catalogue
    Then the plugin rejects with "not-entitled" reason "not-found"
