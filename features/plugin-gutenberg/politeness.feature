@plugin-gutenberg @tooling
Feature: Respectful use of the Gutenberg site
  The plugin identifies itself, spaces its requests by at least 2 seconds,
  sends at most 2 requests per call and caches responses for an hour.

  @wip @TXT-410
  Scenario: Identifying client
    Given the Gutenberg plugin is loaded on the harness
    When the Gutenberg plugin makes a request
    Then the request carries a User-Agent of the form "Golpo/<version> (plugin org.golpo.gutenberg)"

  @wip @TXT-410
  Scenario: Burst of searches
    Given the Gutenberg plugin is loaded on the harness
    When the host issues two Gutenberg searches in quick succession
    Then the second request to the site starts at least 2 seconds after the first

  @wip @TXT-410
  Scenario: Repeated query
    Given the Gutenberg plugin is loaded on the harness
    When the same Gutenberg search is repeated within an hour
    Then the cached Gutenberg result is returned without contacting the site
