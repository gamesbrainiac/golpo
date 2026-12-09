@plugin-package @domain
Feature: API version negotiation
  A plugin is compatible when its API major is supported and its minor is no
  newer than the host's.

  @wip @PLG-106
  Scenario: Older minor is compatible
    Given the host supports API "1.3"
    And a plugin declares apiVersion "1.1"
    When compatibility is checked
    Then the plugin is compatible and receives API "1.1" behaviour

  @wip @PLG-106
  Scenario: Newer minor is incompatible
    Given the host supports API "1.3"
    And a plugin declares apiVersion "1.4"
    When compatibility is checked
    Then the check fails with error "package.api-too-new" stating that an app update is required

  @wip @PLG-106
  Scenario: Retired major is incompatible
    Given the host supports only API major "2"
    And a plugin declares apiVersion "1.2"
    When compatibility is checked
    Then the check fails with error "package.api-unsupported" stating that a plugin update is required
