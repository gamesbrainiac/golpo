@plugin-package @domain
Feature: Validation error reporting and offline validation
  Rejections carry stable codes and readable messages, all field errors are
  reported in one pass, and validation never needs the network.

  @wip @PLG-103
  Scenario: Multiple field errors reported together
    Given a valid manifest
    And the manifest sets "id" to "LibriVox Catalog"
    And the manifest omits "version"
    When the manifest is validated
    Then the validation result lists error "manifest.invalid-field" for field "id"
    And the validation result lists error "manifest.missing-field" for field "version"

  @wip @PLG-102
  Scenario: Error message is user-presentable
    Given a package rejected with error "package.bad-signature"
    When the error message is read
    Then the message explains in plain language that the plugin could not be verified and should not be trusted

  @wip @PLG-111
  Scenario: Validate a file while offline
    Given the device is offline
    And a plugin package file signed by a key already on device
    When the host validates the package
    Then validation completes and reports the package as valid with its publisher
