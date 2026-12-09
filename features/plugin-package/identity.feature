@plugin-package @domain
Feature: Manifest identity fields
  The manifest declares the plugin's identity: id, name, version, author,
  description and API version.

  Scenario: Valid identity
    Given a manifest with fields:
      | field       | value                |
      | id          | org.librivox.catalog |
      | name        | LibriVox Catalog     |
      | version     | 1.2.0                |
      | author      | LibriVox             |
      | description | Search LibriVox.     |
      | apiVersion  | 1.0                  |
    When the manifest is validated
    Then validation passes

  Scenario: Malformed id
    Given a valid manifest
    And the manifest sets "id" to "LibriVox Catalog"
    When the manifest is validated
    Then validation fails with error "manifest.invalid-field" for field "id"

  Scenario: Missing version
    Given a valid manifest
    And the manifest omits "version"
    When the manifest is validated
    Then validation fails with error "manifest.missing-field" for field "version"
