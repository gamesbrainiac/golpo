@plugin-host-api @domain
Feature: Plugin-set User-Agent
  A well-formed User-Agent set by the plugin is passed through unchanged;
  otherwise the host sends its default.

  @wip @PLG-313
  Scenario: Plugin User-Agent passed through
    Given a plugin allowed to fetch from "gutenberg.org"
    When the plugin fetches "https://gutenberg.org/" with the header "User-Agent" set to "GolpoGutenberg/1.0 (+https://example.org/contact)"
    Then the server receives the User-Agent "GolpoGutenberg/1.0 (+https://example.org/contact)"

  @wip @PLG-313
  Scenario: Default User-Agent
    Given a plugin allowed to fetch from "gutenberg.org"
    When the plugin fetches "https://gutenberg.org/" with no User-Agent or one with control characters
    Then the server receives the User-Agent "Golpo/<app version> (plugin <plugin id>)"
