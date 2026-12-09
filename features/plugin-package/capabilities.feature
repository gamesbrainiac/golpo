@plugin-package @domain
Feature: Declared capabilities
  The manifest declares a non-empty list of capabilities drawn from a fixed
  set, and a plugin is only offered host calls for what it declares.

  @wip @PLG-103
  Scenario: Known capabilities accepted
    Given a valid manifest
    And the manifest declares capabilities "search, source, account"
    When the manifest is validated
    Then validation passes
    And the plugin is recorded with capabilities "search, source, account"

  @wip @PLG-103
  Scenario: Unknown capability rejected
    Given a valid manifest
    And the manifest declares capabilities "filesystem"
    When the manifest is validated
    Then validation fails with error "manifest.unknown-capability" naming "filesystem"

  @wip @PLG-103
  Scenario: Empty capability list rejected
    Given a valid manifest
    And the manifest declares capabilities ""
    When the manifest is validated
    Then validation fails with error "manifest.missing-field" for field "capabilities"

  @wip @PLG-112
  Scenario: Texts capability accepted
    Given a valid manifest
    And the manifest declares capabilities "texts, search"
    When the manifest is validated
    Then validation passes
    And the plugin is recorded as able to search for and provide ebook files as well as audiobooks

  @wip @PLG-112
  Scenario: Texts alone is allowed
    Given a valid manifest
    And the manifest declares capabilities "texts"
    And the manifest declares network permissions "catalogue.example.org, files.example.org"
    When the manifest is validated
    Then validation passes
    And the plugin is never asked for audiobook search results or downloads

  @wip @PLG-103
  Scenario: Source without search is allowed
    Given a valid manifest
    And the manifest declares capabilities "metadata"
    When the manifest is validated
    Then validation passes
    And the plugin is never asked for search results
