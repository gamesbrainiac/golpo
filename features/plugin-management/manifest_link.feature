@plugin-management @domain
Feature: Install from a manifest link, a manifest file or a release's assets
  Outside App Store-safe mode a plugin can be installed in its unpacked form:
  a manifest.json with its bundle beside it (a link), a shared manifest.json
  with a picked bundle file, or the manifest and bundle assets of a
  repository release. The unpacked form keeps the trust levels, consent
  screen and update rules of a package. The local fake release server stands
  in for the file host and the repository service.

  @wip @PLG-523
  Scenario: Install from a manifest link
    Given the fake release server serves the manifest "https://cdn.example.org/acme/store-plugin/manifest.json" with the bundle "plugin.js" beside it matching its hash
    When the user installs from the manifest link "https://cdn.example.org/acme/store-plugin/manifest.json"
    Then the host validates the unpacked package
    And the install consent screen is shown for the unpacked package

  @wip @PLG-525
  Scenario: Manifest file with a picked bundle
    Given a manifest.json shared to the app that names the bundle "plugin.js"
    When the user picks the bundle file "plugin.js" that matches the manifest's hash
    Then the host validates the manifest and bundle pair
    And the install consent screen is shown for the unpacked package

  @wip @PLG-525
  Scenario: Wrong bundle picked
    Given a manifest.json shared to the app that names the bundle "plugin.js"
    When the user picks a bundle file that does not match the manifest's hash
    Then the install is refused with the message "This plugin is damaged or has been tampered with"
    And no way to install it is offered
    And nothing is staged

  @wip @PLG-523
  Scenario: Bundle missing
    Given the fake release server serves the manifest "https://cdn.example.org/acme/store-plugin/manifest.json" whose bundle "plugin.js" is not found beside it
    When the user installs from the manifest link "https://cdn.example.org/acme/store-plugin/manifest.json"
    Then the install is refused with the message "The plugin file named in this manifest was not found next to it"
    And nothing is staged

  @wip @PLG-523
  Scenario: Bundle on another host
    Given the fake release server serves the manifest "https://cdn.example.org/acme/store-plugin/manifest.json" that names a bundle on the host "files.example.com"
    When the user installs from the manifest link "https://cdn.example.org/acme/store-plugin/manifest.json"
    Then the install is refused with the message "The plugin file must be hosted next to its manifest"
    And no request is made to "files.example.com"
    And nothing is staged

  @wip @PLG-524
  Scenario: Release with manifest and bundle only
    Given the fake release server has the repository "https://github.com/acme/store-plugin" whose latest release "v1.3.0" has "manifest.json" and "plugin.js" but no ".golpo" asset
    When the user installs from the repository address "https://github.com/acme/store-plugin"
    Then the host validates the manifest and bundle assets as an unpacked package
    And the consent screen names the repository "acme/store-plugin" and the release version "1.3.0"

  @wip @PLG-524
  Scenario: Both forms present
    Given the fake release server has the repository "https://github.com/acme/store-plugin" whose latest release "v1.3.0" has a ".golpo" asset and also "manifest.json" and "plugin.js"
    When the user installs from the repository address "https://github.com/acme/store-plugin"
    Then the host uses the ".golpo" asset
    And no request is made for the release's manifest.json

  @wip @PLG-524
  Scenario: Manifest asset without its bundle
    Given the fake release server has the repository "https://github.com/acme/store-plugin" whose latest release "v1.3.0" has "manifest.json" but not the bundle it names
    When the user installs from the repository address "https://github.com/acme/store-plugin"
    Then the install is refused with the message "The plugin file named in this manifest was not found next to it"
    And nothing is staged

  @wip @PLG-526
  Scenario: Unsigned manifest link shows the warning
    Given the fake release server serves the manifest "https://cdn.example.org/acme/store-plugin/manifest.json" with the bundle "plugin.js" beside it matching its hash
    And the manifest link has no signature
    When the user installs from the manifest link "https://cdn.example.org/acme/store-plugin/manifest.json"
    Then the consent request carries the warning "Unverified plugin — Golpo cannot confirm who made this"
    And the risk tick is required

  @wip @PLG-524
  Scenario: Update source is the manifest link
    Given the fake release server serves the manifest "https://cdn.example.org/acme/store-plugin/manifest.json" with the bundle "plugin.js" beside it matching its hash
    When the user installs from the manifest link "https://cdn.example.org/acme/store-plugin/manifest.json"
    Then the consent request states that Golpo will contact "cdn.example.org" to look for updates
    And a later update check compares the manifest's version and applies the link update rules

  @wip @PLG-527
  Scenario: Manifest link hidden in safe mode
    Given App Store-safe mode is on
    When the add-plugin sources are resolved
    Then no manifest link, manifest file or manifest-release entry point is offered
    And no request is made to "cdn.example.org"
